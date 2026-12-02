BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
}

Describe 'Script source' {
    It 'does not hardcode a password or convert plain text into a SecureString' {
        $repo = Get-LabTestRepoRoot
        $files = @(Get-ChildItem -LiteralPath (Join-Path -Path $repo -ChildPath 'scripts') -File)
        $files.Count | Should -BeGreaterThan 4
        foreach ($file in $files) {
            $text = Get-Content -LiteralPath $file.FullName -Raw
            $text | Should -Not -Match 'ConvertTo-SecureString'
            $text | Should -Not -Match 'AsPlainText'
            $text | Should -Not -Match 'Correct-Horse-9'
            $text | Should -Not -Match 'Password123'
            $text | Should -Not -Match 'P@ssw0rd'
        }
    }
}
