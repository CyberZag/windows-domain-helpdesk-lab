BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Install-TestActiveDirectoryStub
    $repo = Get-LabTestRepoRoot
    $script:LeaverScript = Join-Path -Path $repo -ChildPath 'scripts/Disable-LabLeaver.ps1'
    $script:DisabledOu = 'OU=Disabled,DC=corp,DC=contoso,DC=local'
    $script:StaffDn = 'CN=Cam Nguyen,OU=Staff,DC=corp,DC=contoso,DC=local'
    $script:FinanceDn = 'CN=Finance,OU=Groups,DC=corp,DC=contoso,DC=local'
    $script:DomainUsersDn = 'CN=Domain Users,CN=Users,DC=corp,DC=contoso,DC=local'
}

Describe 'Disable-LabLeaver' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Get-ADUser -MockWith {
            param($Identity)
            return [pscustomobject]@{
                SamAccountName    = $Identity
                Enabled           = $true
                DistinguishedName = 'CN=Cam Nguyen,OU=Staff,DC=corp,DC=contoso,DC=local'
            }
        }
        Mock -CommandName Get-ADPrincipalGroupMembership -MockWith {
            return @(
                [pscustomobject]@{ SamAccountName = 'Finance'; DistinguishedName = 'CN=Finance,OU=Groups,DC=corp,DC=contoso,DC=local' }
                [pscustomobject]@{ SamAccountName = 'Domain Users'; DistinguishedName = 'CN=Domain Users,CN=Users,DC=corp,DC=contoso,DC=local' }
            )
        }
        Mock -CommandName Disable-ADAccount -MockWith { }
        Mock -CommandName Remove-ADGroupMember -MockWith { }
        Mock -CommandName Move-ADObject -MockWith { }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'disables the account, removes extra groups, and moves it' {
        $result = Invoke-LabChecked -Path $script:LeaverScript -Parameter @{
            Identity        = 'c.nguyen'
            DisabledOU      = $script:DisabledOu
            RequestNote     = 'Ticket 04 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'IDENTITY CHECK'
        ($result.Output -join "`n") | Should -Match 'Offboarding recorded'
        Should -Invoke -CommandName Disable-ADAccount -Times 1 -ParameterFilter { $Identity -eq 'c.nguyen' }
        Should -Invoke -CommandName Remove-ADGroupMember -Times 1 -ParameterFilter {
            $Identity -eq $script:FinanceDn -and $Members -eq 'c.nguyen'
        }
        Should -Invoke -CommandName Remove-ADGroupMember -Times 0 -ParameterFilter { $Identity -eq $script:DomainUsersDn }
        Should -Invoke -CommandName Move-ADObject -Times 1 -ParameterFilter {
            $Identity -eq $script:StaffDn -and $TargetPath -eq $script:DisabledOu
        }
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows.Action) | Should -Contain 'Disabled'
        @($report.Rows.Action) | Should -Contain 'GroupRemoved'
        @($report.Rows.Action) | Should -Contain 'SkippedPrimaryGroup'
        @($report.Rows.Action) | Should -Contain 'Moved'
        $report.Text | Should -Match 'Ticket 04 practice'
    }

    It 'does not change the account under -WhatIf' {
        $result = Invoke-LabChecked -Path $script:LeaverScript -Parameter @{
            Identity        = 'c.nguyen'
            DisabledOU      = $script:DisabledOu
            RequestNote     = 'Ticket 04 practice'
            ReportDirectory = $script:TestDir
            WhatIf          = $true
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'WhatIf'
        Should -Invoke -CommandName Disable-ADAccount -Times 0
        Should -Invoke -CommandName Remove-ADGroupMember -Times 0
        Should -Invoke -CommandName Move-ADObject -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        $report.Text | Should -Match 'Finance'
    }

    It 'still removes groups and moves an account that is already disabled' {
        Mock -CommandName Get-ADUser -MockWith {
            return [pscustomobject]@{
                SamAccountName    = 'c.nguyen'
                Enabled           = $false
                DistinguishedName = 'CN=Cam Nguyen,OU=Staff,DC=corp,DC=contoso,DC=local'
            }
        }
        $result = Invoke-LabChecked -Path $script:LeaverScript -Parameter @{
            Identity        = 'c.nguyen'
            DisabledOU      = $script:DisabledOu
            RequestNote     = 'Ticket 04 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        Should -Invoke -CommandName Disable-ADAccount -Times 0
        Should -Invoke -CommandName Remove-ADGroupMember -Times 1
        Should -Invoke -CommandName Move-ADObject -Times 1
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows.Action) | Should -Contain 'AlreadyDisabled'
    }

    It 'makes no change when offboarding is already complete' {
        Mock -CommandName Get-ADUser -MockWith {
            return [pscustomobject]@{
                SamAccountName    = 'c.nguyen'
                Enabled           = $false
                DistinguishedName = 'CN=Cam Nguyen,OU=Disabled,DC=corp,DC=contoso,DC=local'
            }
        }
        Mock -CommandName Get-ADPrincipalGroupMembership -MockWith {
            return [pscustomobject]@{
                SamAccountName    = 'Domain Users'
                DistinguishedName = 'CN=Domain Users,CN=Users,DC=corp,DC=contoso,DC=local'
            }
        }
        $result = Invoke-LabChecked -Path $script:LeaverScript -Parameter @{
            Identity        = 'c.nguyen'
            DisabledOU      = 'ou=disabled, dc=corp, dc=contoso, dc=local'
            RequestNote     = 'Ticket 04 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'already offboarded'
        Should -Invoke -CommandName Disable-ADAccount -Times 0
        Should -Invoke -CommandName Remove-ADGroupMember -Times 0
        Should -Invoke -CommandName Move-ADObject -Times 0
    }

    It 'does not disable a missing account' {
        Mock -CommandName Get-ADUser -MockWith { return $null }
        $result = Invoke-LabChecked -Path $script:LeaverScript -Parameter @{
            Identity        = 'c.nguyen'
            DisabledOU      = $script:DisabledOu
            RequestNote     = 'Ticket 04 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error.Exception.Message | Should -Match 'No account found'
        Should -Invoke -CommandName Disable-ADAccount -Times 0
        Should -Invoke -CommandName Move-ADObject -Times 0
    }

    It 'rejects a bad Disabled OU before it looks up the account' {
        $result = Invoke-LabChecked -Path $script:LeaverScript -Parameter @{
            Identity        = 'c.nguyen'
            DisabledOU      = 'Disabled'
            RequestNote     = 'Ticket 04 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error.Exception.Message | Should -Match 'distinguished name'
        Should -Invoke -CommandName Get-ADUser -Times 0
    }
}
