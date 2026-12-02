BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Install-TestActiveDirectoryStub
    $repo = Get-LabTestRepoRoot
    $script:ResetScript = Join-Path -Path $repo -ChildPath 'scripts/Reset-LabUserPassword.ps1'
    $script:SecretText = 'Correct-Horse-9'
}

Describe 'Reset-LabUserPassword' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        $script:Secret = ConvertTo-TestSecureString -Text $script:SecretText
        Mock -CommandName Read-Host -MockWith { throw 'Read-Host was not expected in this test.' }
        Mock -CommandName Get-ADUser -MockWith {
            return [pscustomobject]@{
                SamAccountName = $Identity
                Enabled        = $true
                LockedOut      = $false
            }
        }
        Mock -CommandName Set-ADAccountPassword -MockWith { }
        Mock -CommandName Set-ADUser -MockWith { }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'reminds the operator, resets the password, and leaves the password out of the report' {
        $result = Invoke-LabChecked -Path $script:ResetScript -Parameter @{
            Identity          = 'a.okonkwo'
            RequestNote       = 'Ticket 01 practice'
            ReportDirectory   = $script:TestDir
            TemporaryPassword = $script:Secret
            Confirm           = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'IDENTITY CHECK'
        ($result.Output -join "`n") | Should -Match 'callback'
        ($result.Output -join "`n") | Should -Match 'Password reset for a.okonkwo'
        Should -Invoke -CommandName Set-ADAccountPassword -Times 1 -ParameterFilter {
            $Identity -eq 'a.okonkwo' -and $Reset -eq $true -and ($NewPassword -is [securestring])
        }
        Should -Invoke -CommandName Set-ADUser -Times 1 -ParameterFilter {
            $Identity -eq 'a.okonkwo' -and $ChangePasswordAtLogon -eq $true
        }
        Should -Invoke -CommandName Read-Host -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'Reset' }).Count | Should -Be 1
        $report.Text | Should -Match 'Ticket 01 practice'
        $report.Text.Contains($script:SecretText) | Should -BeFalse
    }

    It 'does not change a password under -WhatIf' {
        $result = Invoke-LabChecked -Path $script:ResetScript -Parameter @{
            Identity        = 'a.okonkwo'
            RequestNote     = 'Ticket 01 practice'
            ReportDirectory = $script:TestDir
            WhatIf          = $true
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'IDENTITY CHECK'
        ($result.Output -join "`n") | Should -Match 'WhatIf'
        Should -Invoke -CommandName Set-ADAccountPassword -Times 0
        Should -Invoke -CommandName Set-ADUser -Times 0
        Should -Invoke -CommandName Read-Host -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'WhatIf' }).Count | Should -Be 1
    }

    It 'prompts for a password only after confirmation when one was not supplied' {
        Mock -CommandName Read-Host -MockWith { return (ConvertTo-TestSecureString -Text 'Correct-Horse-9') }
        $result = Invoke-LabChecked -Path $script:ResetScript -Parameter @{
            Identity        = 'a.okonkwo'
            RequestNote     = 'Ticket 01 practice'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        Should -Invoke -CommandName Read-Host -Times 1
        Should -Invoke -CommandName Set-ADAccountPassword -Times 1
        $report = Get-LabReport -Directory $script:TestDir
        $report.Text.Contains($script:SecretText) | Should -BeFalse
    }

    It 'does not reset a missing account' {
        Mock -CommandName Get-ADUser -MockWith { return $null }
        $result = Invoke-LabChecked -Path $script:ResetScript -Parameter @{
            Identity          = 'a.okonkwo'
            RequestNote       = 'Ticket 01 practice'
            ReportDirectory   = $script:TestDir
            TemporaryPassword = $script:Secret
            Confirm           = $false
        }
        $result.Error.Exception.Message | Should -Match 'No account found'
        Should -Invoke -CommandName Set-ADAccountPassword -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'NotFound' }).Count | Should -Be 1
    }

    It 'does not reset a disabled account' {
        Mock -CommandName Get-ADUser -MockWith {
            return [pscustomobject]@{
                SamAccountName = 'c.nguyen'
                Enabled        = $false
                LockedOut      = $false
            }
        }
        $result = Invoke-LabChecked -Path $script:ResetScript -Parameter @{
            Identity          = 'c.nguyen'
            RequestNote       = 'Ticket 04 practice'
            ReportDirectory   = $script:TestDir
            TemporaryPassword = $script:Secret
            Confirm           = $false
        }
        $result.Error.Exception.Message | Should -Match 'disabled'
        Should -Invoke -CommandName Set-ADAccountPassword -Times 0
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'RefusedDisabled' }).Count | Should -Be 1
    }

    It 'rejects a bad identity before it looks up the account' {
        $result = Invoke-LabChecked -Path $script:ResetScript -Parameter @{
            Identity          = '1bad'
            RequestNote       = 'Ticket 01 practice'
            ReportDirectory   = $script:TestDir
            TemporaryPassword = $script:Secret
            Confirm           = $false
        }
        $result.Error.Exception.Message | Should -Match 'SamAccountName'
        Should -Invoke -CommandName Get-ADUser -Times 0
        Should -Invoke -CommandName Set-ADAccountPassword -Times 0
    }
}
