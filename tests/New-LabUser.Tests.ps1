BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Install-TestActiveDirectoryStub
    $repo = Get-LabTestRepoRoot
    $script:NewUser = Join-Path -Path $repo -ChildPath 'scripts/New-LabUser.ps1'
    $script:SampleCsv = Join-Path -Path $repo -ChildPath 'samples/new-hires.csv'
    $script:StaffOu = 'OU=Staff,DC=corp,DC=contoso,DC=local'
    $script:SecretText = 'Correct-Horse-9'
}

Describe 'New-LabUser' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        $script:Secret = ConvertTo-TestSecureString -Text $script:SecretText
        Mock -CommandName Read-Host -MockWith { throw 'Read-Host was not expected in this test.' }
        Mock -CommandName Get-ADOrganizationalUnit -MockWith {
            return [pscustomobject]@{ DistinguishedName = $Identity }
        }
        Mock -CommandName Get-ADGroup -MockWith {
            return [pscustomobject]@{
                SamAccountName    = $Identity
                DistinguishedName = "CN=$Identity,OU=Groups,DC=corp,DC=contoso,DC=local"
            }
        }
        Mock -CommandName Get-ADUser -MockWith { return $null }
        Mock -CommandName New-ADUser -MockWith { }
        Mock -CommandName Set-ADUser -MockWith { }
        Mock -CommandName Add-ADGroupMember -MockWith { }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'creates new hires, adds department groups, and keeps the password out of the report' {
        $csv = Write-HireCsv -Directory $script:TestDir -DataLines @(
            (Get-HireCsvLine -SamAccountName 'a.okonkwo' -GivenName 'Amira' -Surname 'Okonkwo' -Department 'Helpdesk' -Title 'Service Desk Analyst')
            (Get-HireCsvLine -SamAccountName 'b.singh' -GivenName 'Baljit' -Surname 'Singh' -Department 'Finance' -Title 'Accounts Payable Clerk')
        )
        $result = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath             = $csv
            TargetOU            = $script:StaffOu
            ReportDirectory     = $script:TestDir
            TemporaryPassword   = $script:Secret
            Confirm             = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'Created=2'
        Should -Invoke -CommandName New-ADUser -Times 2 -ParameterFilter {
            $ChangePasswordAtLogon -eq $true -and $Enabled -eq $true -and $Path -eq $script:StaffOu -and ($AccountPassword -is [securestring])
        }
        Should -Invoke -CommandName New-ADUser -Times 1 -ParameterFilter { $SamAccountName -eq 'a.okonkwo' }
        Should -Invoke -CommandName Set-ADUser -Times 2 -ParameterFilter { $ChangePasswordAtLogon -eq $true }
        Should -Invoke -CommandName Add-ADGroupMember -Times 1 -ParameterFilter { $Identity -eq 'Role-Helpdesk' -and $Members -eq 'a.okonkwo' }
        Should -Invoke -CommandName Add-ADGroupMember -Times 1 -ParameterFilter { $Identity -eq 'Role-Finance' -and $Members -eq 'b.singh' }
        Should -Invoke -CommandName Add-ADGroupMember -Times 0 -ParameterFilter { $Identity -eq 'Everyone-Share' }
        Should -Invoke -CommandName Read-Host -Times 0

        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'Created' }).Count | Should -Be 2
        $report.Text.Contains($script:SecretText) | Should -BeFalse
    }

    It 'skips an account that already exists' {
        Mock -CommandName Get-ADUser -MockWith {
            param($Filter)
            if ($Filter -like '*a.okonkwo*') {
                return [pscustomobject]@{ SamAccountName = 'a.okonkwo'; Enabled = $true }
            }
            return $null
        }
        $csv = Write-HireCsv -Directory $script:TestDir -DataLines @(
            (Get-HireCsvLine -SamAccountName 'a.okonkwo' -GivenName 'Amira' -Surname 'Okonkwo' -Department 'Helpdesk')
            (Get-HireCsvLine -SamAccountName 'c.nguyen' -GivenName 'Cam' -Surname 'Nguyen' -Department 'Staff')
        )
        $result = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath           = $csv
            TargetOU          = $script:StaffOu
            ReportDirectory   = $script:TestDir
            TemporaryPassword = $script:Secret
            Confirm           = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'Created=1'
        ($result.Output -join "`n") | Should -Match 'SkippedExisting=1'
        Should -Invoke -CommandName New-ADUser -Times 1 -ParameterFilter { $SamAccountName -eq 'c.nguyen' }
        Should -Invoke -CommandName New-ADUser -Times 0 -ParameterFilter { $SamAccountName -eq 'a.okonkwo' }
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'SkippedExists' }).Count | Should -Be 1
    }

    It 'does not create users or ask for a password when -WhatIf is set' {
        $result = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath         = $script:SampleCsv
            TargetOU        = $script:StaffOu
            ReportDirectory = $script:TestDir
            WhatIf          = $true
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'WhatIf=10'
        Should -Invoke -CommandName New-ADUser -Times 0
        Should -Invoke -CommandName Add-ADGroupMember -Times 0
        Should -Invoke -CommandName Set-ADUser -Times 0
        Should -Invoke -CommandName Read-Host -Times 0
        Should -Invoke -CommandName Get-ADGroup -Times 3
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'WhatIf' }).Count | Should -Be 10
    }

    It 'refuses the whole file when a department is unknown' {
        $csv = Write-HireCsv -Directory $script:TestDir -DataLines @(
            (Get-HireCsvLine -SamAccountName 'a.okonkwo' -GivenName 'Amira' -Surname 'Okonkwo' -Department 'Helpdesk')
            (Get-HireCsvLine -SamAccountName 'z.sales' -GivenName 'Zoe' -Surname 'Sales' -Department 'Sales')
        )
        $result = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath           = $csv
            TargetOU          = $script:StaffOu
            ReportDirectory   = $script:TestDir
            TemporaryPassword = $script:Secret
            Confirm           = $false
        }
        $result.Error | Should -Not -BeNullOrEmpty
        $result.Error.Exception.Message | Should -Match 'invalid row'
        Should -Invoke -CommandName New-ADUser -Times 0
        Should -Invoke -CommandName Get-ADOrganizationalUnit -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'ValidationFailed' }).Count | Should -Be 1
    }

    It 'refuses a duplicate SamAccountName before creating anyone' {
        $csv = Write-HireCsv -Directory $script:TestDir -DataLines @(
            (Get-HireCsvLine -SamAccountName 'a.okonkwo' -GivenName 'Amira' -Surname 'Okonkwo' -Department 'Helpdesk')
            (Get-HireCsvLine -SamAccountName 'a.okonkwo' -GivenName 'Amira' -Surname 'Okonkwo' -Department 'Helpdesk')
        )
        $result = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath           = $csv
            TargetOU          = $script:StaffOu
            ReportDirectory   = $script:TestDir
            TemporaryPassword = $script:Secret
            Confirm           = $false
        }
        $result.Error.Exception.Message | Should -Match 'invalid row'
        Should -Invoke -CommandName New-ADUser -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        $report.Text | Should -Match 'Duplicate SamAccountName'
    }

    It 'refuses a password column in the CSV' {
        $path = Join-Path -Path $script:TestDir -ChildPath 'bad.csv'
        Set-Content -LiteralPath $path -Encoding utf8 -Value @(
            'SamAccountName,GivenName,Surname,Department,Title,UserPrincipalName,Password'
            'a.okonkwo,Amira,Okonkwo,Helpdesk,Analyst,a.okonkwo@corp.contoso.local,Correct-Horse-9'
        )
        $result = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath         = $path
            TargetOU        = $script:StaffOu
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error.Exception.Message | Should -Match 'password column'
        Should -Invoke -CommandName New-ADUser -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        $report.Text.Contains($script:SecretText) | Should -BeFalse
    }

    It 'refuses a missing column and a bad OU without calling Active Directory' {
        $path = Join-Path -Path $script:TestDir -ChildPath 'bad.csv'
        Set-Content -LiteralPath $path -Encoding utf8 -Value @(
            'SamAccountName,GivenName,Surname'
            'a.okonkwo,Amira,Okonkwo'
        )
        $missing = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath         = $path
            TargetOU        = $script:StaffOu
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $missing.Error.Exception.Message | Should -Match 'missing column'
        Should -Invoke -CommandName Get-ADOrganizationalUnit -Times 0

        $csv = Write-HireCsv -Directory $script:TestDir -DataLines @(
            (Get-HireCsvLine -SamAccountName 'a.okonkwo' -GivenName 'Amira' -Surname 'Okonkwo' -Department 'Helpdesk')
        )
        $badOu = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath         = $csv
            TargetOU        = 'Staff'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $badOu.Error.Exception.Message | Should -Match 'distinguished name'
    }

    It 'does not create anyone when a department group is missing' {
        Mock -CommandName Get-ADGroup -MockWith {
            param($Identity)
            if ($Identity -eq 'Role-Finance') {
                return $null
            }
            return [pscustomobject]@{
                SamAccountName    = $Identity
                DistinguishedName = "CN=$Identity,OU=Groups,DC=corp,DC=contoso,DC=local"
            }
        }
        $csv = Write-HireCsv -Directory $script:TestDir -DataLines @(
            (Get-HireCsvLine -SamAccountName 'b.singh' -GivenName 'Baljit' -Surname 'Singh' -Department 'Finance')
        )
        $result = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath           = $csv
            TargetOU          = $script:StaffOu
            ReportDirectory   = $script:TestDir
            TemporaryPassword = $script:Secret
            Confirm           = $false
        }
        $result.Error.Exception.Message | Should -Match 'Finance'
        Should -Invoke -CommandName New-ADUser -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'GroupNotFound' }).Count | Should -Be 1
    }

    It 'rejects a short temporary password before creating the account' {
        $csv = Write-HireCsv -Directory $script:TestDir -DataLines @(
            (Get-HireCsvLine -SamAccountName 'a.okonkwo' -GivenName 'Amira' -Surname 'Okonkwo' -Department 'Helpdesk')
        )
        $result = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath           = $csv
            TargetOU          = $script:StaffOu
            ReportDirectory   = $script:TestDir
            TemporaryPassword = (ConvertTo-TestSecureString -Text 'short')
            Confirm           = $false
        }
        $result.Error.Exception.Message | Should -Match 'at least 8'
        Should -Invoke -CommandName New-ADUser -Times 0
    }

    It 'uses a custom department map when one is passed' {
        $csv = Write-HireCsv -Directory $script:TestDir -DataLines @(
            (Get-HireCsvLine -SamAccountName 'c.nguyen' -GivenName 'Cam' -Surname 'Nguyen' -Department 'Staff')
        )
        $result = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath             = $csv
            TargetOU            = $script:StaffOu
            ReportDirectory     = $script:TestDir
            TemporaryPassword   = $script:Secret
            DepartmentGroupMap  = @{ Staff = @('Interns') }
            Confirm             = $false
        }
        $result.Error | Should -BeNullOrEmpty
        Should -Invoke -CommandName Add-ADGroupMember -Times 1 -ParameterFilter { $Identity -eq 'Interns' -and $Members -eq 'c.nguyen' }
        Should -Invoke -CommandName Add-ADGroupMember -Times 0 -ParameterFilter { $Identity -eq 'Everyone-Share' }
    }

    It 'records an Active Directory error and still finishes the report' {
        Mock -CommandName New-ADUser -MockWith {
            if ($SamAccountName -eq 'b.singh') {
                throw 'The directory rejected the new account.'
            }
        }
        $csv = Write-HireCsv -Directory $script:TestDir -DataLines @(
            (Get-HireCsvLine -SamAccountName 'a.okonkwo' -GivenName 'Amira' -Surname 'Okonkwo' -Department 'Helpdesk')
            (Get-HireCsvLine -SamAccountName 'b.singh' -GivenName 'Baljit' -Surname 'Singh' -Department 'Finance')
        )
        $result = Invoke-LabChecked -Path $script:NewUser -Parameter @{
            CsvPath           = $csv
            TargetOU          = $script:StaffOu
            ReportDirectory   = $script:TestDir
            TemporaryPassword = $script:Secret
            Confirm           = $false
        }
        $result.Error.Exception.Message | Should -Match '1 error'
        Should -Invoke -CommandName New-ADUser -Times 2
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'Created' -and $_.SamAccountName -eq 'a.okonkwo' }).Count | Should -Be 1
        @($report.Rows | Where-Object { $_.Action -eq 'Error' -and $_.SamAccountName -eq 'b.singh' }).Count | Should -Be 1
        $report.Text.Contains($script:SecretText) | Should -BeFalse
    }
}
