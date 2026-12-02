BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Install-TestActiveDirectoryStub
    $repo = Get-LabTestRepoRoot
    $script:DirectoryScript = Join-Path -Path $repo -ChildPath 'scripts/New-LabDirectory.ps1'
    $script:BackupScript = Join-Path -Path $repo -ChildPath 'scripts/Backup-LabGpo.ps1'
    $script:StaleScript = Join-Path -Path $repo -ChildPath 'scripts/Get-LabStaleAccount.ps1'
    $script:ExpiryScript = Join-Path -Path $repo -ChildPath 'scripts/Get-LabPasswordExpiry.ps1'
    $script:MemberScript = Join-Path -Path $repo -ChildPath 'scripts/Get-LabGroupMember.ps1'
    $script:OuSample = Join-Path -Path $repo -ChildPath 'samples/ous.csv'
    $script:GroupSample = Join-Path -Path $repo -ChildPath 'samples/groups.csv'
    $script:DomainDn = 'DC=corp,DC=contoso,DC=local'
}

Describe 'Directory samples' {
    It 'lists every OU parent before the OU that needs it' {
        $rows = @(Import-Csv -LiteralPath $script:OuSample)
        $rows.Count | Should -BeGreaterThan 10
        $known = @{ $script:DomainDn = $true }
        foreach ($row in $rows) {
            $parent = $row.ParentDn.Trim()
            $known.ContainsKey($parent) | Should -BeTrue
            $dn = 'OU={0},{1}' -f $row.Name.Trim(), $parent
            $known[$dn] = $true
        }
    }

    It 'keeps AGDLP role groups global and resource groups domain local' {
        $rows = @(Import-Csv -LiteralPath $script:GroupSample)
        $resource = @($rows | Where-Object { $_.Name -like 'Res-*' })
        $roles = @($rows | Where-Object { $_.Name -like 'Role-*' })
        $resource.Count | Should -BeGreaterThan 0
        $roles.Count | Should -BeGreaterThan 0
        foreach ($row in $resource) {
            $row.GroupScope | Should -Be 'DomainLocal'
            $row.MemberOf | Should -BeNullOrEmpty
        }
        foreach ($row in $roles) {
            $row.GroupScope | Should -Be 'Global'
        }
        @($rows | Where-Object { $_.Name -eq 'Role-Helpdesk' }).MemberOf | Should -Match 'Res-Share-Company-Modify'
    }
}

Describe 'New-LabDirectory' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Get-ADOrganizationalUnit -MockWith { return $null }
        Mock -CommandName Get-ADGroup -MockWith { return $null }
        Mock -CommandName New-ADOrganizationalUnit -MockWith { }
        Mock -CommandName New-ADGroup -MockWith { }
        Mock -CommandName Add-ADGroupMember -MockWith { }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'creates an OU and nests a role group into a resource group' {
        $ou = Join-Path -Path $script:TestDir -ChildPath 'ous.csv'
        $groups = Join-Path -Path $script:TestDir -ChildPath 'groups.csv'
        Set-Content -LiteralPath $ou -Encoding utf8 -Value @(
            'Name,ParentDn'
            'Corp,"DC=corp,DC=contoso,DC=local"'
        )
        Set-Content -LiteralPath $groups -Encoding utf8 -Value @(
            'Name,GroupScope,GroupCategory,Path,MemberOf'
            'Res-Share-Company-Read,DomainLocal,Security,"OU=Resources,OU=Groups,OU=Corp,DC=corp,DC=contoso,DC=local",'
            'Role-Staff,Global,Security,"OU=Roles,OU=Groups,OU=Corp,DC=corp,DC=contoso,DC=local",Res-Share-Company-Read'
        )
        $result = Invoke-LabChecked -Path $script:DirectoryScript -Parameter @{
            OuCsvPath       = $ou
            GroupCsvPath    = $groups
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'OuCreated=1'
        ($result.Output -join "`n") | Should -Match 'Nested=1'
        Should -Invoke -CommandName New-ADOrganizationalUnit -Times 1 -ParameterFilter { $Name -eq 'Corp' -and $ProtectedFromAccidentalDeletion -eq $true }
        Should -Invoke -CommandName Add-ADGroupMember -Times 1 -ParameterFilter { $Identity -eq 'Res-Share-Company-Read' -and $Members -eq 'Role-Staff' }
    }

    It 'does not create or nest anything under -WhatIf' {
        $result = Invoke-LabChecked -Path $script:DirectoryScript -Parameter @{
            OuCsvPath       = $script:OuSample
            GroupCsvPath    = $script:GroupSample
            ReportDirectory = $script:TestDir
            WhatIf          = $true
        }
        $result.Error | Should -BeNullOrEmpty
        Should -Invoke -CommandName New-ADOrganizationalUnit -Times 0
        Should -Invoke -CommandName New-ADGroup -Times 0
        Should -Invoke -CommandName Add-ADGroupMember -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'WhatIf' }).Count | Should -BeGreaterThan 0
    }
}

Describe 'Backup-LabGpo' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Backup-GPO -MockWith {
            return [pscustomobject]@{ DisplayName = 'Lab-Password-Policy' }
        }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'backs up every GPO into the folder' {
        $dest = Join-Path -Path $script:TestDir -ChildPath 'gpo'
        $result = Invoke-LabChecked -Path $script:BackupScript -Parameter @{
            BackupDirectory = $dest
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'Backed up 1'
        Test-Path -LiteralPath $dest | Should -BeTrue
        Should -Invoke -CommandName Backup-GPO -Times 1 -ParameterFilter { $All -eq $true -and $Path -eq $dest }
    }

    It 'does not call Backup-GPO under -WhatIf' {
        $dest = Join-Path -Path $script:TestDir -ChildPath 'gpo'
        $result = Invoke-LabChecked -Path $script:BackupScript -Parameter @{
            BackupDirectory = $dest
            Name            = 'Lab-Password-Policy'
            ReportDirectory = $script:TestDir
            WhatIf          = $true
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'WhatIf'
        Should -Invoke -CommandName Backup-GPO -Times 0
        Test-Path -LiteralPath $dest | Should -BeFalse
    }
}

Describe 'Get-LabStaleAccount' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Search-ADAccount -MockWith {
            param([switch] $UsersOnly, [switch] $ComputersOnly)
            if ($UsersOnly) {
                return [pscustomobject]@{
                    SamAccountName = 'c.nguyen'
                    Name           = 'Cam Nguyen'
                    ObjectClass    = 'user'
                    LastLogonDate  = (Get-Date).AddDays(-120)
                    Enabled        = $true
                }
            }
            if ($ComputersOnly) {
                return [pscustomobject]@{
                    SamAccountName = 'TOR-WS001$'
                    Name           = 'TOR-WS001'
                    ObjectClass    = 'computer'
                    LastLogonDate  = (Get-Date).AddDays(-200)
                    Enabled        = $true
                }
            }
            return $null
        }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'lists an inactive user and an inactive computer' {
        $result = Invoke-LabChecked -Path $script:StaleScript -Parameter @{
            Days            = 90
            ReportDirectory = $script:TestDir
        }
        $result.Error | Should -BeNullOrEmpty
        $rows = @($result.Output | Where-Object { $_.PSObject.Properties.Name -contains 'SamAccountName' })
        $rows.Count | Should -Be 2
        Should -Invoke -CommandName Search-ADAccount -Times 1 -ParameterFilter { $UsersOnly -eq $true -and $AccountInactive -eq $true }
        Should -Invoke -CommandName Search-ADAccount -Times 1 -ParameterFilter { $ComputersOnly -eq $true }
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'Stale' }).Count | Should -Be 2
    }
}

Describe 'Get-LabPasswordExpiry' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Get-ADUser -MockWith {
            return @(
                [pscustomobject]@{
                    SamAccountName                     = 'a.okonkwo'
                    PasswordNeverExpires               = $false
                    'msDS-UserPasswordExpiryTimeComputed' = (Get-Date).AddDays(3).ToFileTime()
                }
                [pscustomobject]@{
                    SamAccountName                     = 'b.singh'
                    PasswordNeverExpires               = $false
                    'msDS-UserPasswordExpiryTimeComputed' = (Get-Date).AddDays(-1).ToFileTime()
                }
                [pscustomobject]@{
                    SamAccountName                     = 'e.berg'
                    PasswordNeverExpires               = $false
                    'msDS-UserPasswordExpiryTimeComputed' = (Get-Date).AddDays(40).ToFileTime()
                }
                [pscustomobject]@{
                    SamAccountName                     = 'lab.admin'
                    PasswordNeverExpires               = $true
                    'msDS-UserPasswordExpiryTimeComputed' = 0
                }
            )
        }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'returns expired and soon-to-expire users and skips the rest' {
        $result = Invoke-LabChecked -Path $script:ExpiryScript -Parameter @{
            WithinDays      = 14
            ReportDirectory = $script:TestDir
        }
        $result.Error | Should -BeNullOrEmpty
        $rows = @($result.Output | Where-Object { $_.PSObject.Properties.Name -contains 'SamAccountName' })
        $rows.SamAccountName | Should -Be @('a.okonkwo', 'b.singh')
        ($rows | Where-Object { $_.SamAccountName -eq 'b.singh' }).State | Should -Be 'Expired'
    }
}

Describe 'Get-LabGroupMember' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Get-ADGroup -MockWith {
            param($Identity)
            return [pscustomobject]@{ SamAccountName = $Identity }
        }
        Mock -CommandName Get-ADGroupMember -MockWith {
            return [pscustomobject]@{ SamAccountName = 'a.okonkwo'; objectClass = 'user' }
        }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'lists a direct member of a role group' {
        $result = Invoke-LabChecked -Path $script:MemberScript -Parameter @{
            Group           = 'Role-Helpdesk'
            ReportDirectory = $script:TestDir
        }
        $result.Error | Should -BeNullOrEmpty
        $rows = @($result.Output | Where-Object { $_.PSObject.Properties.Name -contains 'MemberSam' })
        $rows[0].GroupSam | Should -Be 'Role-Helpdesk'
        $rows[0].MemberSam | Should -Be 'a.okonkwo'
        Should -Invoke -CommandName Get-ADGroupMember -Times 1 -ParameterFilter { $Identity -eq 'Role-Helpdesk' }
    }
}
