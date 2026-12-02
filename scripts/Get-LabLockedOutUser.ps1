#Requires -Version 5.1
<#
.SYNOPSIS
    Lists locked-out user accounts in the lab domain.

.DESCRIPTION
    Runs Search-ADAccount -LockedOut -UsersOnly and writes the names to the
    pipeline, a CSV report, and a text log. This script does not unlock anyone
    and does not reset a password. Use it to see who is locked before you
    verify the caller and run Unlock-LabUser.ps1.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report. The default is the reports folder
    at the root of this repo.

.PARAMETER SearchBase
    Optional distinguished name to limit the search, for example
    OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local. When omitted, the whole domain is searched.

.EXAMPLE
    .\Get-LabLockedOutUser.ps1

    Lists locked users in the lab domain and writes a report.

.EXAMPLE
    .\Get-LabLockedOutUser.ps1 -SearchBase 'OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local'

    Lists locked users under the TOR user OU only.

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    An AI coding assistant drafted this script. Run it yourself on the lab domain.
    Read-only. It does not change accounts.

.OUTPUTS
    One object per locked user (SamAccountName, Name, Enabled, LockedOut), then a summary line.
    Also writes a CSV report and a text log.
#>
[CmdletBinding()]
param(
    [string] $ReportDirectory = '',

    [string] $SearchBase = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

$searchDn = $SearchBase.Trim()
if (-not [string]::IsNullOrWhiteSpace($searchDn) -and -not (Test-LabDistinguishedName -DistinguishedName $searchDn)) {
    throw "SearchBase does not look like a distinguished name. Example: OU=Staff,DC=corp,DC=contoso,DC=local"
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Get-LabLockedOutUser'

Assert-LabActiveDirectoryReady -CommandName @('Search-ADAccount')

$searchParams = @{
    LockedOut   = $true
    UsersOnly   = $true
    ErrorAction = 'Stop'
}
if (-not [string]::IsNullOrWhiteSpace($searchDn)) {
    $searchParams['SearchBase'] = $searchDn
}

$found = Search-ADAccount @searchParams
if ($null -eq $found) {
    $locked = @()
}
else {
    $locked = @($found)
}

if ($locked.Count -eq 0) {
    $scope = 'the whole domain'
    if (-not [string]::IsNullOrWhiteSpace($searchDn)) {
        $scope = $searchDn
    }
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'NoLockedAccounts' -Detail "No locked user accounts in $scope."
    Write-Output 'No locked accounts.'
    Write-Output "Report: $($report.CsvPath)"
    return
}

foreach ($account in $locked) {
    $sam = ''
    $name = ''
    $enabled = $false
    if ($null -ne $account.PSObject.Properties['SamAccountName']) {
        $sam = [string] $account.SamAccountName
    }
    if ($null -ne $account.PSObject.Properties['Name']) {
        $name = [string] $account.Name
    }
    if ($null -ne $account.PSObject.Properties['Enabled'] -and $null -ne $account.Enabled) {
        $enabled = [bool] $account.Enabled
    }

    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Locked' -Detail "Name=$name; Enabled=$enabled"
    Write-Output ([pscustomobject]@{
            SamAccountName = $sam
            Name           = $name
            Enabled        = $enabled
            LockedOut      = $true
        })
}

Write-Output "Locked accounts: $($locked.Count). Report: $($report.CsvPath)"
