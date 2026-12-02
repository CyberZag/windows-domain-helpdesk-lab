BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Install-TestActiveDirectoryStub
    $repo = Get-LabTestRepoRoot
    $script:LockedScript = Join-Path -Path $repo -ChildPath 'scripts/Get-LabLockedOutUser.ps1'
    $script:StaffOu = 'OU=Staff,DC=corp,DC=contoso,DC=local'
}

Describe 'Get-LabLockedOutUser' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Search-ADAccount -MockWith { return $null }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'lists locked users and writes them to the report' {
        Mock -CommandName Search-ADAccount -MockWith {
            return @(
                [pscustomobject]@{ SamAccountName = 'b.singh'; Name = 'Baljit Singh'; Enabled = $true }
                [pscustomobject]@{ SamAccountName = 'e.berg'; Name = 'Elise Berg'; Enabled = $true }
            )
        }
        $result = Invoke-LabChecked -Path $script:LockedScript -Parameter @{
            ReportDirectory = $script:TestDir
            SearchBase      = $script:StaffOu
        }
        $result.Error | Should -BeNullOrEmpty
        $people = @($result.Output | Where-Object { $_.PSObject.Properties.Name -contains 'SamAccountName' })
        $people.Count | Should -Be 2
        $people[0].SamAccountName | Should -Be 'b.singh'
        $people[0].LockedOut | Should -BeTrue
        ($result.Output -join "`n") | Should -Match 'Locked accounts: 2'
        Should -Invoke -CommandName Search-ADAccount -Times 1 -ParameterFilter {
            $LockedOut -eq $true -and $UsersOnly -eq $true -and $SearchBase -eq $script:StaffOu
        }
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'Locked' }).Count | Should -Be 2
    }

    It 'says when nobody is locked' {
        $result = Invoke-LabChecked -Path $script:LockedScript -Parameter @{
            ReportDirectory = $script:TestDir
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'No locked accounts'
        Should -Invoke -CommandName Search-ADAccount -Times 1 -ParameterFilter {
            $LockedOut -eq $true -and $UsersOnly -eq $true
        }
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'NoLockedAccounts' }).Count | Should -Be 1
    }

    It 'rejects a bad search base before it searches' {
        $result = Invoke-LabChecked -Path $script:LockedScript -Parameter @{
            ReportDirectory = $script:TestDir
            SearchBase      = 'Staff'
        }
        $result.Error.Exception.Message | Should -Match 'distinguished name'
        Should -Invoke -CommandName Search-ADAccount -Times 0
    }
}
