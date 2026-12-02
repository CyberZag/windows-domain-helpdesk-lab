#Requires -Version 5.1
<#
.SYNOPSIS
    Lists lab users and computers that have not logged on for a number of days.

.DESCRIPTION
    Uses Search-ADAccount -AccountInactive. This script only reads. It does not
    disable or move anyone. A stale row is a prompt to open a ticket, not a
    deletion. LastLogonDate is not replicated to every domain controller, so
    run this on the domain controller you treat as the source of truth and say
    which one in the ticket.

.PARAMETER Days
    Inactivity window. The default is 90. Allowed range is 1 to 3650.

.PARAMETER SearchBase
    Optional OU distinguished name. When omitted, the whole domain is searched.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report.

.EXAMPLE
    .\Get-LabStaleAccount.ps1 -Days 90 -SearchBase 'OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local'

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    Read-only.

.OUTPUTS
    One object per stale account, then a summary line. Also a CSV report and a log.
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 3650)]
    [int] $Days = 90,

    [string] $SearchBase = '',

    [string] $ReportDirectory = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

$searchDn = $SearchBase.Trim()
if (-not [string]::IsNullOrWhiteSpace($searchDn) -and -not (Test-LabDistinguishedName -DistinguishedName $searchDn)) {
    throw "SearchBase does not look like an OU distinguished name. Example: OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local"
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Get-LabStaleAccount'
Assert-LabActiveDirectoryReady -CommandName @('Search-ADAccount')

$window = New-TimeSpan -Days $Days
$common = @{
    AccountInactive = $true
    TimeSpan        = $window
    ErrorAction     = 'Stop'
}
if (-not [string]::IsNullOrWhiteSpace($searchDn)) {
    $common['SearchBase'] = $searchDn
}

$userParams = $common.Clone()
$userParams['UsersOnly'] = $true
$computerParams = $common.Clone()
$computerParams['ComputersOnly'] = $true

$foundUsers = Search-ADAccount @userParams
$foundComputers = Search-ADAccount @computerParams
$accounts = @()
if ($null -ne $foundUsers) {
    $accounts += @($foundUsers)
}
if ($null -ne $foundComputers) {
    $accounts += @($foundComputers)
}

if ($accounts.Count -eq 0) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'None' -Detail "No inactive accounts in $Days day(s)."
    Write-Output "No inactive accounts in $Days day(s)."
    Write-Output "Report: $($report.CsvPath)"
    return
}

foreach ($account in $accounts) {
    $sam = ''
    $name = ''
    $class = ''
    $last = ''
    $enabled = $false
    if ($null -ne $account.PSObject.Properties['SamAccountName']) { $sam = [string] $account.SamAccountName }
    if ($null -ne $account.PSObject.Properties['Name']) { $name = [string] $account.Name }
    if ($null -ne $account.PSObject.Properties['ObjectClass']) { $class = [string] $account.ObjectClass }
    if ($null -ne $account.PSObject.Properties['LastLogonDate'] -and $null -ne $account.LastLogonDate) {
        $last = ([datetime] $account.LastLogonDate).ToString('yyyy-MM-dd')
    }
    if ($null -ne $account.PSObject.Properties['Enabled'] -and $null -ne $account.Enabled) { $enabled = [bool] $account.Enabled }
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Stale' -Detail "Class=$class; Name=$name; LastLogonDate=$last; Enabled=$enabled"
    Write-Output ([pscustomobject]@{
            SamAccountName = $sam
            Name           = $name
            ObjectClass    = $class
            LastLogonDate  = $last
            Enabled        = $enabled
            InactiveDays   = $Days
        })
}

Write-Output "Inactive accounts: $($accounts.Count). Window: $Days day(s). Report: $($report.CsvPath)"
