#Requires -Version 5.1
<#
.SYNOPSIS
    Unlocks one lab user after an identity check.

.DESCRIPTION
    Prints an identity-check reminder, reads LockedOut, and unlocks the account
    only when it is locked and still enabled. If the account is not locked, no
    change is made. A disabled account is refused. -WhatIf reports what it would
    do and does not unlock the account.

.PARAMETER Identity
    SamAccountName of the lab user, for example b.singh.

.PARAMETER RequestNote
    One line that says why you are unlocking the account, usually the ticket
    number. Do not put a password here. It is written to the report.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report. The default is the reports folder
    at the root of this repo.

.EXAMPLE
    .\Unlock-LabUser.ps1 -Identity b.singh -RequestNote 'Ticket 02 practice' -WhatIf

    Shows the reminder and does not unlock the account.

.EXAMPLE
    .\Unlock-LabUser.ps1 -Identity b.singh -RequestNote 'Ticket 02 practice'

    Asks you to confirm, then unlocks the account if it is locked and enabled.

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    An AI coding assistant drafted this script. Run it yourself on the lab domain.
    Confirm the caller before you answer the confirmation prompt.
    A password reset is a separate step: use Reset-LabUserPassword.ps1.

.OUTPUTS
    The identity reminder, a short result, a CSV report, and a text log.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $Identity,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $RequestNote,

    [string] $ReportDirectory = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

$reminder = Get-LabIdentityReminder
Write-Output $reminder

$sam = $Identity.Trim()
$note = $RequestNote.Trim()
if (-not (Test-LabSamAccountName -SamAccountName $sam)) {
    throw "Identity '$sam' is not a lab SamAccountName. Use 1-20 characters: a letter first, then letters, digits, dot, or hyphen."
}
if (-not (Test-LabRequestNote -RequestNote $note)) {
    throw 'RequestNote must be a single line of 1 to 200 characters. Do not put a password in RequestNote.'
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Unlock-LabUser'
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Reminder' -Detail 'Identity reminder was shown. Confirm the caller before relying on this unlock.'
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Request' -Detail $note

Assert-LabActiveDirectoryReady -CommandName @('Get-ADUser', 'Unlock-ADAccount')

$user = $null
try {
    $user = Get-ADUser -Identity $sam -Properties Enabled, LockedOut -ErrorAction Stop
}
catch {
    $user = $null
    Write-Verbose $_.Exception.Message
}
if ($null -eq $user) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'NotFound' -Detail 'No matching account. No change was made.'
    throw "No account found for '$sam'. No change was made. See $($report.CsvPath)"
}

$enabled = $false
if ($null -ne $user.PSObject.Properties['Enabled'] -and $null -ne $user.Enabled) {
    $enabled = [bool] $user.Enabled
}
if (-not $enabled) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'RefusedDisabled' -Detail 'Account is disabled. It was not unlocked.'
    throw "Account '$sam' is disabled. It was not unlocked. See $($report.CsvPath)"
}

if ($null -eq $user.PSObject.Properties['LockedOut'] -or $null -eq $user.LockedOut) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Error' -Detail 'LockedOut was not returned. No change was made.'
    throw "Could not read LockedOut for '$sam'. No change was made. See $($report.CsvPath)"
}

if (-not [bool] $user.LockedOut) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'NotLocked' -Detail 'Account is not locked. No change was made.'
    Write-Output "Account '$sam' is not locked. No change was made."
    Write-Output "Report: $($report.CsvPath)"
    return
}

$action = "Unlock $sam. Request: $note"
if (-not $PSCmdlet.ShouldProcess($sam, $action)) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'WhatIf' -Detail $action
    Write-Output "WhatIf: $sam was not unlocked."
    Write-Output "Report: $($report.CsvPath)"
    return
}

Unlock-ADAccount -Identity $sam -Confirm:$false -ErrorAction Stop
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Unlocked' -Detail 'Account unlocked. The password was not changed.'
Write-Output "Unlocked $sam. The password was not changed."
Write-Output 'If they still cannot sign in, reset the password only after you verify the caller again.'
Write-Output "Report: $($report.CsvPath)"
Write-Output "Log: $($report.LogPath)"
