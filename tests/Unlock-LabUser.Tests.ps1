BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Install-TestActiveDirectoryStub
    $repo = Get-LabTestRepoRoot
    $script:UnlockScript = Join-Path -Path $repo -ChildPath 'scripts/Unlock-LabUser.ps1'
}

Describe 'Unlock-LabUser' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Get-ADUser -MockWith {
            return [pscustomobject]@{
                SamAccountName = $Identity
                Enabled        = $true
                LockedOut      = $true
            }
        }
        Mock -CommandName Unlock-ADAccount -MockWith { }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'reminds the operator and unlocks a locked account' {
        $result = Invoke-LabChecked -Path $script:UnlockScript -Parameter @{
            Identity        = 'b.singh'
            RequestNote     = 'Ticket 02 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'IDENTITY CHECK'
        ($result.Output -join "`n") | Should -Match 'Unlocked b.singh'
        Should -Invoke -CommandName Unlock-ADAccount -Times 1 -ParameterFilter { $Identity -eq 'b.singh' }
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'Unlocked' }).Count | Should -Be 1
        $report.Text | Should -Match 'Ticket 02 practice'
    }

    It 'does not change an account that is not locked' {
        Mock -CommandName Get-ADUser -MockWith {
            return [pscustomobject]@{
                SamAccountName = 'b.singh'
                Enabled        = $true
                LockedOut      = $false
            }
        }
        $result = Invoke-LabChecked -Path $script:UnlockScript -Parameter @{
            Identity        = 'b.singh'
            RequestNote     = 'Ticket 02 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'not locked'
        Should -Invoke -CommandName Unlock-ADAccount -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'NotLocked' }).Count | Should -Be 1
    }

    It 'does not unlock under -WhatIf' {
        $result = Invoke-LabChecked -Path $script:UnlockScript -Parameter @{
            Identity        = 'b.singh'
            RequestNote     = 'Ticket 02 practice'
            ReportDirectory = $script:TestDir
            WhatIf          = $true
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'WhatIf'
        Should -Invoke -CommandName Unlock-ADAccount -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'WhatIf' }).Count | Should -Be 1
    }

    It 'does not unlock a disabled account' {
        Mock -CommandName Get-ADUser -MockWith {
            return [pscustomobject]@{
                SamAccountName = 'c.nguyen'
                Enabled        = $false
                LockedOut      = $true
            }
        }
        $result = Invoke-LabChecked -Path $script:UnlockScript -Parameter @{
            Identity        = 'c.nguyen'
            RequestNote     = 'Ticket 02 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error.Exception.Message | Should -Match 'disabled'
        Should -Invoke -CommandName Unlock-ADAccount -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'RefusedDisabled' }).Count | Should -Be 1
    }

    It 'does not unlock a missing account' {
        Mock -CommandName Get-ADUser -MockWith { throw 'not found' }
        $result = Invoke-LabChecked -Path $script:UnlockScript -Parameter @{
            Identity        = 'b.singh'
            RequestNote     = 'Ticket 02 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error.Exception.Message | Should -Match 'No account found'
        Should -Invoke -CommandName Unlock-ADAccount -Times 0
    }

    It 'stops when LockedOut cannot be read' {
        Mock -CommandName Get-ADUser -MockWith {
            return [pscustomobject]@{
                SamAccountName = 'b.singh'
                Enabled        = $true
            }
        }
        $result = Invoke-LabChecked -Path $script:UnlockScript -Parameter @{
            Identity        = 'b.singh'
            RequestNote     = 'Ticket 02 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error.Exception.Message | Should -Match 'LockedOut'
        Should -Invoke -CommandName Unlock-ADAccount -Times 0
    }
}
