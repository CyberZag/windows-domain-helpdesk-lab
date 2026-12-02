# Test doubles and small file helpers. Not a Pester test file.
# The stand-in Active Directory commands exist so Pester can mock them on a PC that is not in a domain.

function ConvertTo-TestSecureString {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Text
    )

    $secret = New-Object -TypeName System.Security.SecureString
    foreach ($char in $Text.ToCharArray()) {
        $secret.AppendChar($char)
    }
    return $secret
}

function Initialize-TestDirectory {
    [CmdletBinding()]
    param()

    $path = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('lab-helpdesk-' + [guid]::NewGuid().ToString('n'))
    New-Item -ItemType Directory -Path $path | Out-Null
    return $path
}

function Get-LabTestRepoRoot {
    [CmdletBinding()]
    param()

    return (Resolve-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '..')).Path
}

function Write-HireCsv {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Directory,

        [Parameter(Mandatory = $true)]
        [string[]] $DataLines,

        [string] $Header = 'SamAccountName,GivenName,Surname,Department,Title,UserPrincipalName'
    )

    $path = Join-Path -Path $Directory -ChildPath 'hires.csv'
    $lines = @($Header) + @($DataLines)
    Set-Content -LiteralPath $path -Value $lines -Encoding utf8
    return $path
}

function Get-HireCsvLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $SamAccountName,

        [Parameter(Mandatory = $true)]
        [string] $GivenName,

        [Parameter(Mandatory = $true)]
        [string] $Surname,

        [Parameter(Mandatory = $true)]
        [string] $Department,

        [string] $Title = 'Analyst',

        [string] $UserPrincipalName = ''
    )

    if ([string]::IsNullOrWhiteSpace($UserPrincipalName)) {
        $UserPrincipalName = "$SamAccountName@corp.contoso.local"
    }
    return "$SamAccountName,$GivenName,$Surname,$Department,$Title,$UserPrincipalName"
}

function Invoke-LabChecked {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [hashtable] $Parameter
    )

    $output = New-Object -TypeName System.Collections.Generic.List[object]
    $failure = $null
    try {
        & $Path @Parameter | ForEach-Object { $output.Add($_) }
    }
    catch {
        $failure = $_
    }
    return [pscustomobject]@{
        Output = $output.ToArray()
        Error  = $failure
    }
}

function Get-LabReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Directory
    )

    $csvFiles = @(
        Get-ChildItem -LiteralPath $Directory -Filter '*.csv' -File |
            Where-Object {
                $firstLine = Get-Content -LiteralPath $_.FullName -TotalCount 1
                if ($firstLine -is [System.Array]) {
                    $firstLine = $firstLine[0]
                }
                $header = ([string] $firstLine).Trim().TrimStart([char]0xFEFF)
                $header -eq 'Timestamp,SamAccountName,Action,Detail'
            } |
            Sort-Object -Property Name
    )
    if ($csvFiles.Count -eq 0) {
        throw "No CSV report in $Directory"
    }
    $imported = Import-Csv -LiteralPath $csvFiles[-1].FullName
    if ($null -eq $imported) {
        $rows = @()
    }
    else {
        $rows = @($imported)
    }

    $logFiles = @(Get-ChildItem -LiteralPath $Directory -Filter '*.log' -File)
    $blob = ''
    foreach ($file in @($csvFiles + $logFiles)) {
        $blob += (Get-Content -LiteralPath $file.FullName -Raw)
    }
    return [pscustomobject]@{
        Rows    = $rows
        Text    = $blob
        CsvPath = $csvFiles[-1].FullName
    }
}

function Install-TestActiveDirectoryStub {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingUsernameAndPasswordParams', '', Justification = 'Nested test doubles copy Active Directory parameter names.')]
    [CmdletBinding()]
    param()

    function global:Get-ADOrganizationalUnit {
        [CmdletBinding()]
        param(
            [string] $Identity
        )
        Write-Verbose $Identity
    }

    function global:Get-ADGroup {
        [CmdletBinding()]
        param(
            [string] $Identity,
            [string] $Filter,
            [string] $SearchBase
        )
        Write-Verbose $Identity
        Write-Verbose $Filter
        Write-Verbose $SearchBase
    }

    function global:Get-ADUser {
        [CmdletBinding()]
        param(
            [string] $Identity,
            [string] $Filter,
            [string[]] $Properties,
            [string] $SearchBase
        )
        Write-Verbose $Identity
        Write-Verbose $Filter
        Write-Verbose $SearchBase
        if ($null -ne $Properties) {
            Write-Verbose ($Properties -join ',')
        }
    }

    function global:New-ADUser {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [string] $Name,
            [string] $DisplayName,
            [string] $GivenName,
            [string] $Surname,
            [string] $SamAccountName,
            [string] $UserPrincipalName,
            [string] $Department,
            [string] $Title,
            [string] $Path,
            [securestring] $AccountPassword,
            [bool] $ChangePasswordAtLogon,
            [bool] $Enabled,
            [string] $Description
        )
        if ($PSCmdlet.ShouldProcess($SamAccountName, 'stub')) {
            Write-Verbose $Name
            Write-Verbose $DisplayName
            Write-Verbose $GivenName
            Write-Verbose $Surname
            Write-Verbose $UserPrincipalName
            Write-Verbose $Department
            Write-Verbose $Title
            Write-Verbose $Path
            Write-Verbose $Description
            Write-Verbose ([string] $ChangePasswordAtLogon)
            Write-Verbose ([string] $Enabled)
            Write-Verbose ([string] ($null -ne $AccountPassword))
        }
    }

    function global:Set-ADUser {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Identity,
            [bool] $ChangePasswordAtLogon,
            [string] $HomeDirectory,
            [string] $HomeDrive
        )
        if ($PSCmdlet.ShouldProcess($Identity, 'stub')) {
            Write-Verbose ([string] $ChangePasswordAtLogon)
            Write-Verbose $HomeDirectory
            Write-Verbose $HomeDrive
        }
    }

    function global:Set-ADAccountPassword {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Identity,
            [switch] $Reset,
            [securestring] $NewPassword
        )
        if ($PSCmdlet.ShouldProcess($Identity, 'stub')) {
            Write-Verbose ([string] $Reset)
            Write-Verbose ([string] ($null -ne $NewPassword))
        }
    }

    function global:Add-ADGroupMember {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Identity,
            [Parameter(Mandatory = $true)]
            [string] $Members
        )
        if ($PSCmdlet.ShouldProcess($Identity, $Members)) {
            Write-Verbose $Members
        }
    }

    function global:Unlock-ADAccount {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Identity
        )
        if ($PSCmdlet.ShouldProcess($Identity, 'stub')) {
            Write-Verbose $Identity
        }
    }

    function global:Disable-ADAccount {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Identity
        )
        if ($PSCmdlet.ShouldProcess($Identity, 'stub')) {
            Write-Verbose $Identity
        }
    }

    function global:Remove-ADGroupMember {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Identity,
            [Parameter(Mandatory = $true)]
            [string] $Members
        )
        if ($PSCmdlet.ShouldProcess($Identity, $Members)) {
            Write-Verbose $Members
        }
    }

    function global:Move-ADObject {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Identity,
            [Parameter(Mandatory = $true)]
            [string] $TargetPath
        )
        if ($PSCmdlet.ShouldProcess($Identity, $TargetPath)) {
            Write-Verbose $TargetPath
        }
    }

    function global:Get-ADPrincipalGroupMembership {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Identity
        )
        Write-Verbose $Identity
    }

    function global:Search-ADAccount {
        [CmdletBinding()]
        param(
            [switch] $LockedOut,
            [switch] $AccountInactive,
            [timespan] $TimeSpan,
            [switch] $UsersOnly,
            [switch] $ComputersOnly,
            [string] $SearchBase
        )
        Write-Verbose ([string] $LockedOut)
        Write-Verbose ([string] $AccountInactive)
        Write-Verbose ([string] $TimeSpan)
        Write-Verbose ([string] $UsersOnly)
        Write-Verbose ([string] $ComputersOnly)
        Write-Verbose $SearchBase
    }

    function global:New-ADOrganizationalUnit {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Name,
            [Parameter(Mandatory = $true)]
            [string] $Path,
            [bool] $ProtectedFromAccidentalDeletion
        )
        if ($PSCmdlet.ShouldProcess($Name, 'stub')) {
            Write-Verbose $Path
            Write-Verbose ([string] $ProtectedFromAccidentalDeletion)
        }
    }

    function global:New-ADGroup {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Name,
            [string] $SamAccountName,
            [string] $GroupScope,
            [string] $GroupCategory,
            [string] $Path,
            [string] $Description
        )
        if ($PSCmdlet.ShouldProcess($Name, 'stub')) {
            Write-Verbose $SamAccountName
            Write-Verbose $GroupScope
            Write-Verbose $GroupCategory
            Write-Verbose $Path
            Write-Verbose $Description
        }
    }

    function global:Get-ADGroupMember {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Identity,
            [switch] $Recursive
        )
        Write-Verbose $Identity
        Write-Verbose ([string] $Recursive)
    }

    function global:Get-GPO {
        [CmdletBinding()]
        param(
            [string] $Name,
            [switch] $All
        )
        Write-Verbose $Name
        Write-Verbose ([string] $All)
    }

    function global:Backup-GPO {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [string] $Name,
            [switch] $All,
            [Parameter(Mandatory = $true)]
            [string] $Path
        )
        if ($PSCmdlet.ShouldProcess($Path, 'stub')) {
            Write-Verbose $Name
            Write-Verbose ([string] $All)
        }
    }

    function global:Add-KdsRootKey {
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [datetime] $EffectiveTime
        )
        if ($PSCmdlet.ShouldProcess($EffectiveTime.ToString('s'), 'stub')) {
            Write-Verbose ($EffectiveTime.ToString('s'))
        }
    }

    function global:New-ADServiceAccount {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '', Justification = 'Test double for the gMSA cmdlet. The value is a computer or group name.')]
        [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
        param(
            [Parameter(Mandatory = $true)]
            [string] $Name,
            [string] $DNSHostName,
            [string[]] $PrincipalsAllowedToRetrieveManagedPassword,
            [string] $Path
        )
        if ($PSCmdlet.ShouldProcess($Name, 'stub')) {
            Write-Verbose $DNSHostName
            Write-Verbose ($PrincipalsAllowedToRetrieveManagedPassword -join ',')
            Write-Verbose $Path
        }
    }

    function global:dsacls {
        [CmdletBinding()]
        param(
            [Parameter(ValueFromRemainingArguments = $true)]
            [string[]] $Argument
        )
        if ($null -ne $Argument) {
            Write-Verbose ($Argument -join ' ')
        }
    }
}
