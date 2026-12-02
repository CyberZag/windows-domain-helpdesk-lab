BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'TestHelpers.ps1')
    Install-TestActiveDirectoryStub
    $repo = Get-LabTestRepoRoot
    $script:DelegateScript = Join-Path -Path $repo -ChildPath 'scripts/Grant-LabOuDelegation.ps1'
    $script:MoveScript = Join-Path -Path $repo -ChildPath 'scripts/Move-LabUser.ps1'
    $script:HomeScript = Join-Path -Path $repo -ChildPath 'scripts/Set-LabUserHome.ps1'
    $script:GmsaScript = Join-Path -Path $repo -ChildPath 'scripts/New-LabGmsa.ps1'
    $script:UserOu = 'OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local'
    $script:Tier0Ou = 'OU=Accounts,OU=Tier0,OU=Admin,OU=Corp,DC=corp,DC=contoso,DC=local'
    $script:GmsaOu = 'OU=gMSA,OU=Service,OU=Corp,DC=corp,DC=contoso,DC=local'
}

Describe 'Grant-LabOuDelegation' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName dsacls -MockWith { }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'applies reset, pwdLastSet, and lockoutTime on a user OU' {
        $result = Invoke-LabChecked -Path $script:DelegateScript -Parameter @{
            OuDn            = $script:UserOu
            Group           = 'Role-ServiceDesk'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'DELEGATION CHECK'
        Should -Invoke -CommandName dsacls -Times 3
        Should -Invoke -CommandName dsacls -Times 1 -ParameterFilter { ($Argument -join ' ') -match 'Reset Password' }
        Should -Invoke -CommandName dsacls -Times 1 -ParameterFilter { ($Argument -join ' ') -match 'lockoutTime' }
        $report = Get-LabReport -Directory $script:TestDir
        @($report.Rows | Where-Object { $_.Action -eq 'Delegated' }).Count | Should -Be 3
    }

    It 'does not run dsacls under -WhatIf' {
        $result = Invoke-LabChecked -Path $script:DelegateScript -Parameter @{
            OuDn            = $script:UserOu
            Group           = 'Role-ServiceDesk'
            ReportDirectory = $script:TestDir
            WhatIf          = $true
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'WhatIf'
        Should -Invoke -CommandName dsacls -Times 0
    }

    It 'refuses an admin OU' {
        $result = Invoke-LabChecked -Path $script:DelegateScript -Parameter @{
            OuDn            = $script:Tier0Ou
            Group           = 'Role-ServiceDesk'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error.Exception.Message | Should -Match 'Refusing'
        Should -Invoke -CommandName dsacls -Times 0
    }
}

Describe 'Move-LabUser' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Get-ADUser -MockWith {
            return [pscustomobject]@{
                SamAccountName    = 'b.singh'
                DistinguishedName = 'CN=Baljit Singh,OU=Finance,OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local'
            }
        }
        Mock -CommandName Move-ADObject -MockWith { }
        Mock -CommandName Add-ADGroupMember -MockWith { }
        Mock -CommandName Remove-ADGroupMember -MockWith { }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'moves the user and swaps role groups' {
        $result = Invoke-LabChecked -Path $script:MoveScript -Parameter @{
            Identity        = 'b.singh'
            TargetOU        = 'OU=Helpdesk,OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local'
            AddGroup        = @('Role-Helpdesk')
            RemoveGroup     = @('Role-Finance')
            RequestNote     = 'Ticket 13'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'IDENTITY CHECK'
        Should -Invoke -CommandName Move-ADObject -Times 1
        Should -Invoke -CommandName Add-ADGroupMember -Times 1 -ParameterFilter { $Identity -eq 'Role-Helpdesk' -and $Members -eq 'b.singh' }
        Should -Invoke -CommandName Remove-ADGroupMember -Times 1 -ParameterFilter { $Identity -eq 'Role-Finance' }
    }

    It 'does not move or edit groups under -WhatIf' {
        $result = Invoke-LabChecked -Path $script:MoveScript -Parameter @{
            Identity        = 'b.singh'
            TargetOU        = 'OU=Helpdesk,OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local'
            AddGroup        = @('Role-Helpdesk')
            RequestNote     = 'Ticket 13'
            ReportDirectory = $script:TestDir
            WhatIf          = $true
        }
        $result.Error | Should -BeNullOrEmpty
        Should -Invoke -CommandName Move-ADObject -Times 0
        Should -Invoke -CommandName Add-ADGroupMember -Times 0
    }

    It 'refuses to remove Domain Users' {
        $result = Invoke-LabChecked -Path $script:MoveScript -Parameter @{
            Identity        = 'b.singh'
            TargetOU        = $script:UserOu
            RemoveGroup     = @('Domain Users')
            RequestNote     = 'Ticket 13'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error.Exception.Message | Should -Match 'Domain Users'
        Should -Invoke -CommandName Remove-ADGroupMember -Times 0
    }
}

Describe 'Set-LabUserHome' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Get-ADUser -MockWith {
            return [pscustomobject]@{ SamAccountName = 'a.okonkwo' }
        }
        Mock -CommandName Set-ADUser -MockWith { }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'sets the home drive and a per-user folder path' {
        $result = Invoke-LabChecked -Path $script:HomeScript -Parameter @{
            Identity        = 'a.okonkwo'
            HomeRoot        = '\\dc01\Home'
            RequestNote     = 'Ticket 03'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error | Should -BeNullOrEmpty
        Should -Invoke -CommandName Set-ADUser -Times 1 -ParameterFilter {
            $Identity -eq 'a.okonkwo' -and $HomeDrive -eq 'H:' -and $HomeDirectory -eq '\\dc01\Home\a.okonkwo'
        }
    }

    It 'does not set the home drive under -WhatIf' {
        $result = Invoke-LabChecked -Path $script:HomeScript -Parameter @{
            Identity        = 'a.okonkwo'
            HomeRoot        = '\\dc01\Home'
            RequestNote     = 'Ticket 03'
            ReportDirectory = $script:TestDir
            WhatIf          = $true
        }
        $result.Error | Should -BeNullOrEmpty
        Should -Invoke -CommandName Set-ADUser -Times 0
    }

    It 'rejects a path that is not a UNC share' {
        $result = Invoke-LabChecked -Path $script:HomeScript -Parameter @{
            Identity        = 'a.okonkwo'
            HomeRoot        = 'C:\Home'
            RequestNote     = 'Ticket 03'
            ReportDirectory = $script:TestDir
            Confirm         = $false
        }
        $result.Error.Exception.Message | Should -Match 'HomeRoot'
        Should -Invoke -CommandName Set-ADUser -Times 0
    }
}

Describe 'New-LabGmsa' {
    BeforeEach {
        $script:TestDir = Initialize-TestDirectory
        Mock -CommandName Add-KdsRootKey -MockWith { }
        Mock -CommandName New-ADServiceAccount -MockWith { }
    }

    AfterEach {
        if ($null -ne $script:TestDir -and (Test-Path -LiteralPath $script:TestDir)) {
            Remove-Item -LiteralPath $script:TestDir -Recurse -Force
        }
    }

    It 'creates a gMSA without taking a password' {
        $result = Invoke-LabChecked -Path $script:GmsaScript -Parameter @{
            Name             = 'gmsa-backup'
            DnsHostName      = 'gmsa-backup.corp.contoso.local'
            AllowedPrincipal = 'TOR-SV001$'
            Path             = $script:GmsaOu
            ReportDirectory  = $script:TestDir
            Confirm          = $false
        }
        $result.Error | Should -BeNullOrEmpty
        ($result.Output -join "`n") | Should -Match 'No password was stored'
        Should -Invoke -CommandName Add-KdsRootKey -Times 1
        Should -Invoke -CommandName New-ADServiceAccount -Times 1 -ParameterFilter {
            $Name -eq 'gmsa-backup' -and $Path -eq $script:GmsaOu
        }
        $report = Get-LabReport -Directory $script:TestDir
        $report.Text | Should -Not -Match 'Password='
    }

    It 'does not create the account under -WhatIf' {
        $result = Invoke-LabChecked -Path $script:GmsaScript -Parameter @{
            Name             = 'gmsa-backup'
            DnsHostName      = 'gmsa-backup.corp.contoso.local'
            AllowedPrincipal = 'TOR-SV001$'
            Path             = $script:GmsaOu
            ReportDirectory  = $script:TestDir
            WhatIf           = $true
        }
        $result.Error | Should -BeNullOrEmpty
        Should -Invoke -CommandName Add-KdsRootKey -Times 0
        Should -Invoke -CommandName New-ADServiceAccount -Times 0
    }

    It 'rejects a name that is not a gMSA' {
        $result = Invoke-LabChecked -Path $script:GmsaScript -Parameter @{
            Name             = 'svc-backup'
            DnsHostName      = 'svc-backup.corp.contoso.local'
            AllowedPrincipal = 'TOR-SV001$'
            Path             = $script:GmsaOu
            ReportDirectory  = $script:TestDir
            Confirm          = $false
        }
        $result.Error.Exception.Message | Should -Match 'gmsa-'
        Should -Invoke -CommandName New-ADServiceAccount -Times 0
    }
}
