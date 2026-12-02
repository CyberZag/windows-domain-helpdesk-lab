#Requires -Version 5.1
<#
.SYNOPSIS
    Backs up lab Group Policy objects to a folder.

.DESCRIPTION
    Exports every GPO, or one GPO named with -Name, into a folder you choose.
    The folder is created only when the backup runs. -WhatIf writes a report and
    does not call Backup-GPO. This script does not change policy settings.

.PARAMETER BackupDirectory
    Folder that will hold the GPO backup. Required.

.PARAMETER Name
    Optional GPO display name. When omitted, every GPO is backed up.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report.

.EXAMPLE
    .\Backup-LabGpo.ps1 -BackupDirectory C:\Lab\gpo-backups -WhatIf

.EXAMPLE
    .\Backup-LabGpo.ps1 -BackupDirectory C:\Lab\gpo-backups -Name 'Lab-Password-Policy'

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    Requires the GroupPolicy module, which is present on a domain controller.

.OUTPUTS
    A summary, a CSV report, and a text log.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $BackupDirectory,

    [string] $Name = '',

    [string] $ReportDirectory = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

if ($BackupDirectory -match '[\r\n;|]') {
    throw 'BackupDirectory contains characters this script does not accept.'
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Backup-LabGpo'

if (-not (Get-Command -Name 'Backup-GPO' -ErrorAction SilentlyContinue)) {
    $available = Get-Module -ListAvailable -Name GroupPolicy
    if ($null -ne $available) {
        Import-Module -Name GroupPolicy -ErrorAction Stop
    }
}
if (-not (Get-Command -Name 'Backup-GPO' -ErrorAction SilentlyContinue)) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'Error' -Detail 'Backup-GPO is not available. On the domain controller run: Import-Module GroupPolicy'
    throw 'The GroupPolicy module is not available. On the lab domain controller run: Import-Module GroupPolicy'
}

$target = if ([string]::IsNullOrWhiteSpace($Name)) { 'all GPOs' } else { $Name.Trim() }
$action = "Back up $target to $BackupDirectory"
if (-not $PSCmdlet.ShouldProcess($BackupDirectory, $action)) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'WhatIf' -Detail $action
    Write-Output "WhatIf: no GPO backup was written."
    Write-Output "Report: $($report.CsvPath)"
    return
}

if (-not (Test-Path -LiteralPath $BackupDirectory)) {
    New-Item -ItemType Directory -Path $BackupDirectory -Force | Out-Null
}

if ([string]::IsNullOrWhiteSpace($Name)) {
    $result = Backup-GPO -All -Path $BackupDirectory -ErrorAction Stop
}
else {
    $result = Backup-GPO -Name $Name.Trim() -Path $BackupDirectory -ErrorAction Stop
}

$count = 0
if ($null -ne $result) {
    $count = @($result).Count
}
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'BackedUp' -Detail "Count=$count; Path=$BackupDirectory"
Write-Output "Backed up $count GPO object(s) to $BackupDirectory"
Write-Output "Report: $($report.CsvPath)"
