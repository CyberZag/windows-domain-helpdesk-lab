BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    $repo = Get-LabTestRepoRoot
    Import-Module -Name (Join-Path -Path $repo -ChildPath 'scripts/LabCommon.psm1') -Force
}

Describe 'Lab input checks' {
    It 'accepts a lab SamAccountName and rejects unsafe ones' {
        Test-LabSamAccountName -SamAccountName 'a.okonkwo' | Should -BeTrue
        Test-LabSamAccountName -SamAccountName 'A' | Should -BeTrue
        Test-LabSamAccountName -SamAccountName '' | Should -BeFalse
        Test-LabSamAccountName -SamAccountName '1user' | Should -BeFalse
        Test-LabSamAccountName -SamAccountName 'has space' | Should -BeFalse
        Test-LabSamAccountName -SamAccountName "quote'" | Should -BeFalse
        Test-LabSamAccountName -SamAccountName 'ends.' | Should -BeFalse
        Test-LabSamAccountName -SamAccountName ('a' * 21) | Should -BeFalse
    }

    It 'accepts a person name used in the sample roster' {
        Test-LabPersonName -Name 'Elise' | Should -BeTrue
        Test-LabPersonName -Name "O'Neil" | Should -BeTrue
        Test-LabPersonName -Name 'Anne-Marie' | Should -BeTrue
        Test-LabPersonName -Name '' | Should -BeFalse
        Test-LabPersonName -Name 'Ann3' | Should -BeFalse
    }

    It 'requires the fictional lab UPN suffix' {
        Test-LabUserPrincipalName -UserPrincipalName 'a.okonkwo@corp.contoso.local' | Should -BeTrue
        Test-LabUserPrincipalName -UserPrincipalName 'A.Okonkwo@CORP.CONTOSO.LOCAL' | Should -BeTrue
        Test-LabUserPrincipalName -UserPrincipalName 'a.okonkwo@example.com' | Should -BeFalse
        Test-LabUserPrincipalName -UserPrincipalName 'not-an-upn' | Should -BeFalse
        Test-LabUserPrincipalName -UserPrincipalName 'bad y@corp.contoso.local' | Should -BeFalse
    }

    It 'checks titles, request notes, and distinguished names' {
        Test-LabTitle -Title 'Service Desk Analyst' | Should -BeTrue
        Test-LabTitle -Title '' | Should -BeFalse
        Test-LabRequestNote -RequestNote 'Ticket 01 practice' | Should -BeTrue
        Test-LabRequestNote -RequestNote ("Ticket `n secret") | Should -BeFalse
        Test-LabRequestNote -RequestNote ('x' * 201) | Should -BeFalse
        Test-LabDistinguishedName -DistinguishedName 'OU=Staff,DC=corp,DC=contoso,DC=local' | Should -BeTrue
        Test-LabDistinguishedName -DistinguishedName 'OU=Disabled, DC=corp, DC=contoso, DC=local' | Should -BeTrue
        Test-LabDistinguishedName -DistinguishedName 'Staff' | Should -BeFalse
        Test-LabContainerDn -DistinguishedName 'DC=corp,DC=contoso,DC=local' | Should -BeTrue
        Test-LabContainerDn -DistinguishedName 'OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local' | Should -BeTrue
        Test-LabContainerDn -DistinguishedName 'Staff' | Should -BeFalse
    }

    It 'reads the parent OU and compares distinguished names loosely' {
        $parent = Get-LabParentDistinguishedName -DistinguishedName 'CN=Amira Okonkwo,OU=Staff,DC=corp,DC=contoso,DC=local'
        $parent | Should -Be 'OU=Staff,DC=corp,DC=contoso,DC=local'
        Test-LabSameDistinguishedName -Left $parent -Right 'ou=staff, dc=corp, dc=contoso, dc=local' | Should -BeTrue
    }

    It 'maps departments to the lab security groups' {
        $staff = Get-LabDepartmentGroup -Department 'Staff'
        $staff.Count | Should -Be 1
        $staff[0] | Should -Be 'Role-Staff'

        $helpdesk = Get-LabDepartmentGroup -Department 'helpdesk'
        $helpdesk.Count | Should -Be 1
        $helpdesk[0] | Should -Be 'Role-Helpdesk'

        Get-LabDepartmentGroup -Department 'Sales' | Should -BeNullOrEmpty
        Get-LabDepartmentGroup -Department '' | Should -BeNullOrEmpty
    }

    It 'rejects an empty custom group list' {
        $map = @{ Staff = @() }
        { Get-LabDepartmentGroup -Department 'Staff' -DepartmentGroupMap $map } | Should -Throw '*empty group list*'
    }

    It 'checks a full new-hire row without Active Directory' {
        $row = [pscustomobject]@{
            SamAccountName    = 'a.okonkwo'
            GivenName         = 'Amira'
            Surname           = 'Okonkwo'
            Department        = 'Helpdesk'
            Title             = 'Service Desk Analyst'
            UserPrincipalName = 'a.okonkwo@corp.contoso.local'
        }
        $checked = Test-LabNewHireRow -Row $row
        $checked.IsValid | Should -BeTrue
        @($checked.Groups) | Should -Be @('Role-Helpdesk')

        $row.Department = 'Sales'
        $bad = Test-LabNewHireRow -Row $row
        $bad.IsValid | Should -BeFalse
        $bad.Error | Should -Match 'not in the map'
    }

    It 'accepts every row in the sample roster' {
        $repo = Get-LabTestRepoRoot
        $sample = Import-Csv -LiteralPath (Join-Path -Path $repo -ChildPath 'samples/new-hires.csv')
        @($sample).Count | Should -Be 10
        foreach ($row in @($sample)) {
            $checked = Test-LabNewHireRow -Row $row
            $checked.IsValid | Should -BeTrue
        }
    }
}

Describe 'Lab passwords and reports' {
    It 'measures a SecureString without turning it into text' {
        $short = ConvertTo-TestSecureString -Text 'short'
        $long = ConvertTo-TestSecureString -Text 'Correct-Horse-9'
        Test-LabSecureStringLength -Secret $short -MinimumLength 8 | Should -BeFalse
        Test-LabSecureStringLength -Secret $long -MinimumLength 8 | Should -BeTrue
        Test-LabSecureStringLength -Secret $null -MinimumLength 8 | Should -BeFalse
    }

    It 'rejects a short supplied password and does not prompt' {
        Mock -CommandName Read-Host -ModuleName LabCommon -MockWith { throw 'Read-Host was not expected.' }
        $short = ConvertTo-TestSecureString -Text 'short'
        { Get-LabTemporaryPassword -TemporaryPassword $short -MinimumLength 8 } | Should -Throw '*at least 8*'
        Should -Invoke -CommandName Read-Host -ModuleName LabCommon -Times 0
    }

    It 'prompts once when no password was supplied' {
        Mock -CommandName Read-Host -ModuleName LabCommon -MockWith { return (ConvertTo-TestSecureString -Text 'Correct-Horse-9') }
        $secret = Get-LabTemporaryPassword -MinimumLength 8 -Prompt 'Temporary password'
        $secret.Length | Should -Be 15
        Should -Invoke -CommandName Read-Host -ModuleName LabCommon -Times 1
    }

    It 'writes a CSV row with a comma in the detail and no secret' {
        $dir = Initialize-TestDirectory
        try {
            $paths = Get-LabReportPath -ReportDirectory $dir -Prefix 'Unit'
            Write-LabReportRow -CsvPath $paths.CsvPath -LogPath $paths.LogPath -SamAccountName 'a.okonkwo' -Action 'Request' -Detail 'Ticket 01, password not included'
            $row = Import-Csv -LiteralPath $paths.CsvPath
            $row.Detail | Should -Be 'Ticket 01, password not included'
            $raw = Get-Content -LiteralPath $paths.CsvPath -Raw
            $raw | Should -Not -Match 'Correct-Horse-9'
        }
        finally {
            Remove-Item -LiteralPath $dir -Recurse -Force
        }
    }

    It 'points the default report folder at the repo reports directory' {
        $dir = Resolve-LabReportDirectory -ReportDirectory ''
        $dir | Should -Match 'reports$'
    }

    It 'includes the identity check text' {
        $text = Get-LabIdentityReminder
        $text | Should -Match 'IDENTITY CHECK'
        $text | Should -Match 'callback'
        $text | Should -Match 'Do not write the password'
    }

    It 'stops when Active Directory commands are missing' {
        Mock -CommandName Get-Module -ModuleName LabCommon -MockWith { return $null }
        Mock -CommandName Get-Command -ModuleName LabCommon -MockWith { return $null }
        { Assert-LabActiveDirectoryReady -CommandName @('Get-ADUser') } | Should -Throw '*ActiveDirectory*'
    }
}
