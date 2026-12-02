#Requires -Version 5.1
<#
.SYNOPSIS
    Sets a lab user's home drive and home folder path.

.DESCRIPTION
    Sets HomeDrive and HomeDirectory. The folder path is the share root plus
    the SamAccountName. This script does not create the folder and it does not
    set NTFS rights. Create the folder and grant the user Modify on their own
    folder before they sign in. There is no mail server in this lab. Record a
    mailbox request on the joiner ticket. Do not invent a mailbox.

.PARAMETER Identity
    SamAccountName.

.PARAMETER HomeRoot
    UNC share root, for example \\dc01\Home. No trailing slash.

.PARAMETER HomeDrive
    Drive letter including the colon. The default is H:.

.PARAMETER RequestNote
    One line, usually the ticket number. Do not put a password here.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report.

.EXAMPLE
    .\Set-LabUserHome.ps1 -Identity a.okonkwo -HomeRoot '\\dc01\Home' -RequestNote 'Ticket 03' -WhatIf

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.

.OUTPUTS
    A short result, a CSV report, and a text log.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $Identity,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $HomeRoot,

    [ValidatePattern('^[A-Za-z]:$')]
    [string] $HomeDrive = 'H:',

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $RequestNote,

    [string] $ReportDirectory = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

$sam = $Identity.Trim()
$root = $HomeRoot.Trim().TrimEnd('\')
$note = $RequestNote.Trim()
if (-not (Test-LabSamAccountName -SamAccountName $sam)) {
    throw "Identity '$sam' is not a lab SamAccountName."
}
if ($root -notmatch '^\\\\[A-Za-z0-9.-]+\\[A-Za-z0-9$._-]+$') {
    throw "HomeRoot must look like \\server\share. Got: $root"
}
if (-not (Test-LabRequestNote -RequestNote $note)) {
    throw 'RequestNote must be a single line of 1 to 200 characters. Do not put a password in RequestNote.'
}

$homePath = '{0}\{1}' -f $root, $sam
$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Set-LabUserHome'
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Request' -Detail $note
Assert-LabActiveDirectoryReady -CommandName @('Get-ADUser', 'Set-ADUser')

$user = $null
try {
    $user = Get-ADUser -Identity $sam -ErrorAction Stop
}
catch {
    $user = $null
    Write-Verbose $_.Exception.Message
}
if ($null -eq $user) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'NotFound' -Detail 'No matching account. No change was made.'
    throw "No account found for '$sam'. No change was made."
}

$action = "Set home drive $HomeDrive to $homePath"
if (-not $PSCmdlet.ShouldProcess($sam, $action)) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'WhatIf' -Detail $action
    Write-Output "WhatIf: home drive was not set for $sam."
    Write-Output "Report: $($report.CsvPath)"
    return
}

Set-ADUser -Identity $sam -HomeDrive $HomeDrive -HomeDirectory $homePath -Confirm:$false -ErrorAction Stop
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'HomeSet' -Detail "$HomeDrive $homePath"
Write-Output "Home drive set for $sam. Create the folder and grant Modify on that folder only."
Write-Output "Report: $($report.CsvPath)"
