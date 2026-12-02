#Requires -Version 5.1
# Shared checks and report writing for the lab help-desk scripts.
# Lab, not production. This file does not connect to Active Directory by itself.

Set-StrictMode -Version Latest

function Get-LabIdentityReminder {
    [CmdletBinding()]
    param()

    $lines = @(
        'IDENTITY CHECK'
        'Confirm the caller before you change this account.'
        'Use your help-desk procedure: employee number, a callback to the number on file, or written manager approval.'
        'If you cannot verify the person, stop. Do not reset, unlock, or disable an account you have not verified.'
        'Do not write the password in the ticket, the log, or this repo.'
    )
    return ($lines -join [Environment]::NewLine)
}

function Test-LabSecureStringLength {
    [CmdletBinding()]
    param(
        [securestring] $Secret,
        [ValidateRange(1, 128)]
        [int] $MinimumLength = 8
    )

    if ($null -eq $Secret) {
        return $false
    }
    return ($Secret.Length -ge $MinimumLength)
}

function Get-LabTemporaryPassword {
    <#
    .SYNOPSIS
        Reads a temporary password as a SecureString.
    .DESCRIPTION
        Uses the SecureString you pass in, or prompts with Read-Host -AsSecureString.
        The password is not written to a file by this function.
    #>
    [CmdletBinding()]
    param(
        [securestring] $TemporaryPassword,

        [ValidateRange(8, 128)]
        [int] $MinimumLength = 8,

        [string] $Prompt = 'Temporary password. The user must change it at next logon. It is not saved to a file.'
    )

    $wasSupplied = $PSBoundParameters.ContainsKey('TemporaryPassword')
    if ($wasSupplied) {
        if (-not (Test-LabSecureStringLength -Secret $TemporaryPassword -MinimumLength $MinimumLength)) {
            throw "The temporary password must be at least $MinimumLength characters. It was not saved."
        }
        return $TemporaryPassword
    }

    $secret = Read-Host -Prompt $Prompt -AsSecureString
    if (-not (Test-LabSecureStringLength -Secret $secret -MinimumLength $MinimumLength)) {
        throw "The temporary password must be at least $MinimumLength characters. It was not saved."
    }
    return $secret
}

function Resolve-LabReportDirectory {
    [CmdletBinding()]
    param(
        [string] $ReportDirectory
    )

    if ([string]::IsNullOrWhiteSpace($ReportDirectory)) {
        $repoRoot = Split-Path -Path $PSScriptRoot -Parent
        return (Join-Path -Path $repoRoot -ChildPath 'reports')
    }
    return $ReportDirectory
}

function Get-LabReportPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $ReportDirectory,

        [Parameter(Mandatory = $true)]
        [string] $Prefix
    )

    if ($Prefix -notmatch '^[A-Za-z0-9-]+$') {
        throw "Report prefix must be a simple file name. Got: $Prefix"
    }

    $directory = $ReportDirectory
    if (-not [System.IO.Path]::IsPathRooted($directory)) {
        $directory = Join-Path -Path (Get-Location).Path -ChildPath $directory
    }
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    return [pscustomobject]@{
        CsvPath = (Join-Path -Path $directory -ChildPath "$Prefix-$stamp.csv")
        LogPath = (Join-Path -Path $directory -ChildPath "$Prefix-$stamp.log")
    }
}

function Format-LabCsvField {
    param(
        [string] $Value
    )

    if ($null -eq $Value) {
        return ''
    }
    $text = [string] $Value
    $needsQuotes = $text.Contains('"') -or $text.Contains(',') -or $text.Contains("`n") -or $text.Contains("`r")
    if ($needsQuotes) {
        return '"' + $text.Replace('"', '""') + '"'
    }
    return $text
}

function Write-LabReportRow {
    <#
    .SYNOPSIS
        Appends one row to the lab CSV report and the matching text log.
    .DESCRIPTION
        Callers must not put a password in SamAccountName or Detail.
        Times are the local clock of the machine that runs the script.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $CsvPath,

        [Parameter(Mandatory = $true)]
        [string] $LogPath,

        [Parameter(Mandatory = $true)]
        [string] $Action,

        [string] $SamAccountName = '',

        [string] $Detail = ''
    )

    if ($Detail.Length -gt 500) {
        $Detail = $Detail.Substring(0, 500)
    }

    if (-not (Test-Path -LiteralPath $CsvPath)) {
        Set-Content -LiteralPath $CsvPath -Value 'Timestamp,SamAccountName,Action,Detail' -Encoding utf8
    }

    $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $csvLine = '{0},{1},{2},{3}' -f (Format-LabCsvField -Value $stamp), (Format-LabCsvField -Value $SamAccountName), (Format-LabCsvField -Value $Action), (Format-LabCsvField -Value $Detail)
    Add-Content -LiteralPath $CsvPath -Value $csvLine -Encoding utf8

    $logLine = '{0}  {1}  {2}  {3}' -f $stamp, $SamAccountName, $Action, $Detail
    Add-Content -LiteralPath $LogPath -Value $logLine -Encoding utf8
}

function Test-LabSamAccountName {
    [CmdletBinding()]
    param(
        [string] $SamAccountName
    )

    if ([string]::IsNullOrWhiteSpace($SamAccountName)) {
        return $false
    }
    $name = $SamAccountName.Trim()
    if ($name.Length -gt 20 -or $name.EndsWith('.')) {
        return $false
    }
    return ($name -match '^[A-Za-z][A-Za-z0-9.-]{0,19}$')
}

function Test-LabUserPrincipalName {
    [CmdletBinding()]
    param(
        [string] $UserPrincipalName,

        [string] $ExpectedSuffix = 'corp.contoso.local'
    )

    if ([string]::IsNullOrWhiteSpace($UserPrincipalName) -or [string]::IsNullOrWhiteSpace($ExpectedSuffix)) {
        return $false
    }
    $upn = $UserPrincipalName.Trim()
    $suffix = $ExpectedSuffix.Trim().TrimStart('@').ToLowerInvariant()
    if ($upn.Length -gt 128) {
        return $false
    }
    if ($upn -notmatch '^[A-Za-z0-9._-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$') {
        return $false
    }
    $at = $upn.LastIndexOf('@')
    $hostPart = $upn.Substring($at + 1).ToLowerInvariant()
    return ($hostPart -eq $suffix)
}

function Test-LabPersonName {
    [CmdletBinding()]
    param(
        [string] $Name
    )

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $false
    }
    return ($Name.Trim() -match "^[A-Za-z][A-Za-z '\-]{0,63}$")
}

function Test-LabTitle {
    [CmdletBinding()]
    param(
        [string] $Title
    )

    if ([string]::IsNullOrWhiteSpace($Title)) {
        return $false
    }
    $text = $Title.Trim()
    if ($text.Length -gt 128) {
        return $false
    }
    return ($text -notmatch '[\x00-\x1F]')
}

function Test-LabRequestNote {
    [CmdletBinding()]
    param(
        [string] $RequestNote
    )

    if ([string]::IsNullOrWhiteSpace($RequestNote)) {
        return $false
    }
    if ($RequestNote -match '[\r\n]') {
        return $false
    }
    return ($RequestNote.Trim().Length -le 200)
}

function Test-LabContainerDn {
    [CmdletBinding()]
    param(
        [string] $DistinguishedName
    )

    if ([string]::IsNullOrWhiteSpace($DistinguishedName)) {
        return $false
    }
    $text = $DistinguishedName.Trim()
    if ($text -notmatch 'DC=') {
        return $false
    }
    if ($text -match '^(DC=[^,=]+)(,\s*DC=[^,=]+)+$') {
        return $true
    }
    return (Test-LabDistinguishedName -DistinguishedName $text)
}

function Test-LabDistinguishedName {
    [CmdletBinding()]
    param(
        [string] $DistinguishedName
    )

    if ([string]::IsNullOrWhiteSpace($DistinguishedName)) {
        return $false
    }
    $text = $DistinguishedName.Trim()
    if ($text -notmatch 'DC=') {
        return $false
    }
    return ($text -match '^(OU|CN)=[^,=]+(,\s*(OU|CN|DC)=[^,=]+)+$')
}

function Format-LabDnKey {
    param(
        [string] $DistinguishedName
    )

    $parts = @(
        $DistinguishedName.Trim() -split ',' |
            ForEach-Object { $_.Trim().ToLowerInvariant() } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    )
    return ($parts -join ',')
}

function Get-LabParentDistinguishedName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $DistinguishedName
    )

    $trimmed = $DistinguishedName.Trim()
    $comma = $trimmed.IndexOf(',')
    if ($comma -lt 1 -or $comma -ge ($trimmed.Length - 1)) {
        return ''
    }
    return $trimmed.Substring($comma + 1).Trim()
}

function Test-LabSameDistinguishedName {
    [CmdletBinding()]
    param(
        [string] $Left,
        [string] $Right
    )

    if ([string]::IsNullOrWhiteSpace($Left) -or [string]::IsNullOrWhiteSpace($Right)) {
        return $false
    }
    return ((Format-LabDnKey -DistinguishedName $Left) -eq (Format-LabDnKey -DistinguishedName $Right))
}

function Get-LabDefaultDepartmentGroupMap {
    [CmdletBinding()]
    param()

    return @{
        Helpdesk = @('Role-Helpdesk')
        Finance  = @('Role-Finance')
        Staff    = @('Role-Staff')
    }
}

function Get-LabDepartmentGroup {
    [CmdletBinding()]
    param(
        [string] $Department,
        [hashtable] $DepartmentGroupMap
    )

    if ([string]::IsNullOrWhiteSpace($Department)) {
        return $null
    }

    $map = $DepartmentGroupMap
    if ($null -eq $map) {
        $map = Get-LabDefaultDepartmentGroupMap
    }

    $matchedKey = $null
    foreach ($key in @($map.Keys)) {
        if ([string] $key -eq $Department.Trim()) {
            $matchedKey = [string] $key
            break
        }
    }
    if ($null -eq $matchedKey) {
        return $null
    }

    # Do not pipe the map value. A single string would be split into characters.
    $rawValues = @($map[$matchedKey])
    $names = New-Object -TypeName System.Collections.Generic.List[string]
    foreach ($value in $rawValues) {
        if ($null -eq $value) {
            continue
        }
        $text = ([string] $value).Trim()
        if (-not [string]::IsNullOrWhiteSpace($text)) {
            $names.Add($text)
        }
    }
    if ($names.Count -eq 0) {
        throw "Department '$Department' has an empty group list in the department map."
    }
    return ,$names.ToArray()
}

function Get-LabObjectProperty {
    param(
        $InputObject,
        [string] $Name
    )

    if ($null -eq $InputObject) {
        return ''
    }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($null -eq $property -or $null -eq $property.Value) {
        return ''
    }
    return ([string] $property.Value).Trim()
}

function Test-LabNewHireRow {
    <#
    .SYNOPSIS
        Checks one new-hire CSV row without contacting Active Directory.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [psobject] $Row,

        [hashtable] $DepartmentGroupMap,

        [string] $UpnSuffix = 'corp.contoso.local'
    )

    $problems = New-Object -TypeName System.Collections.Generic.List[string]
    $sam = Get-LabObjectProperty -InputObject $Row -Name 'SamAccountName'
    $given = Get-LabObjectProperty -InputObject $Row -Name 'GivenName'
    $surname = Get-LabObjectProperty -InputObject $Row -Name 'Surname'
    $department = Get-LabObjectProperty -InputObject $Row -Name 'Department'
    $title = Get-LabObjectProperty -InputObject $Row -Name 'Title'
    $upn = Get-LabObjectProperty -InputObject $Row -Name 'UserPrincipalName'

    if (-not (Test-LabSamAccountName -SamAccountName $sam)) {
        $problems.Add('SamAccountName must be 1-20 characters, start with a letter, use only letters, digits, dot, and hyphen, and must not end with a dot.')
    }
    if (-not (Test-LabPersonName -Name $given)) {
        $problems.Add('GivenName is missing or uses characters this lab script does not accept.')
    }
    if (-not (Test-LabPersonName -Name $surname)) {
        $problems.Add('Surname is missing or uses characters this lab script does not accept.')
    }
    if (-not (Test-LabTitle -Title $title)) {
        $problems.Add('Title is missing, longer than 128 characters, or contains a line break.')
    }
    if (-not (Test-LabUserPrincipalName -UserPrincipalName $upn -ExpectedSuffix $UpnSuffix)) {
        $problems.Add("UserPrincipalName must look like name@$UpnSuffix.")
    }

    $groups = $null
    if ([string]::IsNullOrWhiteSpace($department)) {
        $problems.Add('Department is required.')
    }
    else {
        $resolved = Get-LabDepartmentGroup -Department $department -DepartmentGroupMap $DepartmentGroupMap
        if ($null -eq $resolved) {
            $problems.Add("Department '$department' is not in the map. Use Helpdesk, Finance, or Staff, or pass -DepartmentGroupMap.")
        }
        else {
            $groups = @($resolved)
        }
    }

    return [pscustomobject]@{
        IsValid            = ($problems.Count -eq 0)
        Error              = ($problems -join ' ')
        SamAccountName     = $sam
        GivenName          = $given
        Surname            = $surname
        Department         = $department
        Title              = $title
        UserPrincipalName  = $upn
        Groups             = $groups
    }
}

function Assert-LabActiveDirectoryReady {
    <#
    .SYNOPSIS
        Imports the ActiveDirectory module when it is installed, and checks the commands a script needs.
    .DESCRIPTION
        Tests can define stand-in commands before this runs. A missing command stops the script
        before any account change.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]] $CommandName
    )

    $loaded = Get-Module -Name ActiveDirectory
    if ($null -eq $loaded) {
        $available = Get-Module -ListAvailable -Name ActiveDirectory
        if ($null -ne $available) {
            Import-Module -Name ActiveDirectory -ErrorAction Stop
        }
    }

    $missing = New-Object -TypeName System.Collections.Generic.List[string]
    foreach ($name in $CommandName) {
        $command = Get-Command -Name $name -ErrorAction SilentlyContinue
        if ($null -eq $command) {
            $missing.Add($name)
        }
    }
    if ($missing.Count -gt 0) {
        $list = $missing -join ', '
        throw "ActiveDirectory module is not available (missing: $list). On the lab domain controller run: Import-Module ActiveDirectory. Installing AD DS adds this module."
    }
}

Export-ModuleMember -Function @(
    'Get-LabIdentityReminder'
    'Test-LabSecureStringLength'
    'Get-LabTemporaryPassword'
    'Resolve-LabReportDirectory'
    'Get-LabReportPath'
    'Write-LabReportRow'
    'Test-LabSamAccountName'
    'Test-LabUserPrincipalName'
    'Test-LabPersonName'
    'Test-LabTitle'
    'Test-LabRequestNote'
    'Test-LabContainerDn'
    'Test-LabDistinguishedName'
    'Get-LabParentDistinguishedName'
    'Test-LabSameDistinguishedName'
    'Get-LabDefaultDepartmentGroupMap'
    'Get-LabDepartmentGroup'
    'Test-LabNewHireRow'
    'Assert-LabActiveDirectoryReady'
)
