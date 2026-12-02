#Requires -Version 5.1
<#
.SYNOPSIS
    Lists enabled lab users whose password expires soon or has already expired.

.DESCRIPTION
    Reads msDS-UserPasswordExpiryTimeComputed. Accounts set to never expire are
    omitted. This script only reads. It does not reset a password. Run a reset
    only after the identity check in Reset-LabUserPassword.ps1.

.PARAMETER WithinDays
    How far ahead to look. The default is 14. Allowed range is 1 to 365.

.PARAMETER SearchBase
    Optional OU distinguished name.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report.

.EXAMPLE
    .\Get-LabPasswordExpiry.ps1 -WithinDays 14 -SearchBase 'OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local'

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    Read-only. The domain policy in this lab is 90 days. The admin PSO is 60 days.

.OUTPUTS
    One object per matching user, then a summary line. Also a CSV report and a log.
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 365)]
    [int] $WithinDays = 14,

    [string] $SearchBase = '',

    [string] $ReportDirectory = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

$searchDn = $SearchBase.Trim()
if (-not [string]::IsNullOrWhiteSpace($searchDn) -and -not (Test-LabDistinguishedName -DistinguishedName $searchDn)) {
    throw "SearchBase does not look like an OU distinguished name."
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Get-LabPasswordExpiry'
Assert-LabActiveDirectoryReady -CommandName @('Get-ADUser')

function Get-LabExpiryDate {
    param($Value)
    if ($null -eq $Value -or [string]::IsNullOrWhiteSpace([string] $Value)) {
        return $null
    }
    $number = [int64] $Value
    if ($number -eq 0 -or $number -eq 9223372036854775807) {
        return $null
    }
    return [datetime]::FromFileTime($number)
}

$query = @{
    Filter      = 'Enabled -eq $true'
    Properties  = @('msDS-UserPasswordExpiryTimeComputed', 'PasswordNeverExpires', 'DisplayName')
    ErrorAction = 'Stop'
}
if (-not [string]::IsNullOrWhiteSpace($searchDn)) {
    $query['SearchBase'] = $searchDn
}

$found = Get-ADUser @query
if ($null -eq $found) {
    $users = @()
}
else {
    $users = @($found)
}

$deadline = (Get-Date).AddDays($WithinDays)
$expiring = New-Object -TypeName System.Collections.Generic.List[object]
foreach ($user in $users) {
    $never = $false
    if ($null -ne $user.PSObject.Properties['PasswordNeverExpires'] -and $null -ne $user.PasswordNeverExpires) {
        $never = [bool] $user.PasswordNeverExpires
    }
    if ($never) {
        continue
    }
    $raw = $null
    if ($null -ne $user.PSObject.Properties['msDS-UserPasswordExpiryTimeComputed']) {
        $raw = $user.'msDS-UserPasswordExpiryTimeComputed'
    }
    $expiry = Get-LabExpiryDate -Value $raw
    if ($null -eq $expiry) {
        continue
    }
    if ($expiry -gt $deadline) {
        continue
    }
    $sam = [string] $user.SamAccountName
    $state = if ($expiry -lt (Get-Date)) { 'Expired' } else { 'Expiring' }
    $expiring.Add([pscustomobject]@{
            SamAccountName = $sam
            Expiry         = $expiry
            State          = $state
        })
}

if ($expiring.Count -eq 0) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'None' -Detail "No passwords expired or expiring within $WithinDays day(s)."
    Write-Output "No passwords expired or expiring within $WithinDays day(s)."
    Write-Output "Report: $($report.CsvPath)"
    return
}

foreach ($item in $expiring) {
    $when = $item.Expiry.ToString('yyyy-MM-dd')
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $item.SamAccountName -Action $item.State -Detail "Expiry=$when"
    Write-Output ([pscustomobject]@{
            SamAccountName = $item.SamAccountName
            ExpiryDate     = $when
            State          = $item.State
        })
}

Write-Output "Password expiry rows: $($expiring.Count). Window: $WithinDays day(s). Report: $($report.CsvPath)"
