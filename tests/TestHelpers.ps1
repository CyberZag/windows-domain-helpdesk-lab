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
            [string] $Identity
        )
        Write-Verbose $Identity
    }

    function global:Get-ADUser {
        [CmdletBinding()]
        param(
            [string] $Identity,
            [string] $Filter,
            [string[]] $Properties
        )
        Write-Verbose $Identity
        Write-Verbose $Filter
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
            [bool] $ChangePasswordAtLogon
        )
        if ($PSCmdlet.ShouldProcess($Identity, 'stub')) {
            Write-Verbose ([string] $ChangePasswordAtLogon)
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
            [switch] $UsersOnly,
            [string] $SearchBase
        )
        Write-Verbose ([string] $LockedOut)
        Write-Verbose ([string] $UsersOnly)
        Write-Verbose $SearchBase
    }
}
