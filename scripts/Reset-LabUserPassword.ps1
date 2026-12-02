#Requires -Version 5.1
<#
.SYNOPSIS
    Resets one lab user's password and requires a change at next logon.

.DESCRIPTION
    Prints an identity-check reminder, finds the account, and resets the
    password only after you confirm. The new password is read as a SecureString
    and is not written to the log or the CSV report. A disabled account is
    refused so an offboarded user is not reopened by a reset. This script does
    not unlock the account. If the account is also locked, run Unlock-LabUser.ps1
    after you verify the caller again.
    -WhatIf looks up the account and writes a report. It does not change the
    password and it does not prompt for one.

.PARAMETER Identity
    SamAccountName of the lab user, for example a.okonkwo.

.PARAMETER RequestNote
    One line that says why you are resetting the password, usually the ticket
    number. Do not put a password here. It is written to the report.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report. The default is the reports folder
    at the root of this repo.

.PARAMETER TemporaryPassword
    SecureString temporary password. When omitted, the script prompts after
    you confirm the reset. -WhatIf does not prompt.

.PARAMETER MinimumPasswordLength
    Minimum length of the temporary password. The default is 8.

.EXAMPLE
    .\Reset-LabUserPassword.ps1 -Identity a.okonkwo -RequestNote 'Ticket 01 practice' -WhatIf

    Shows the reminder, checks that the account exists, and does not change the password.

.EXAMPLE
    .\Reset-LabUserPassword.ps1 -Identity a.okonkwo -RequestNote 'Ticket 01 practice'

    Asks you to confirm, then asks for a temporary password, then requires a change at next logon.

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    An AI coding assistant drafted this script. Run it yourself on the lab domain.
    Confirm the caller before you answer the confirmation prompt.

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

    [string] $ReportDirectory = '',

    [securestring] $TemporaryPassword,

    [ValidateRange(8, 128)]
    [int] $MinimumPasswordLength = 8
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
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Reset-LabUserPassword'
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Reminder' -Detail 'Identity reminder was shown. Confirm the caller before relying on this reset.'
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Request' -Detail $note

Assert-LabActiveDirectoryReady -CommandName @('Get-ADUser', 'Set-ADAccountPassword', 'Set-ADUser')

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
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'RefusedDisabled' -Detail 'Account is disabled. Password was not reset.'
    throw "Account '$sam' is disabled. Password was not reset. Leave offboarded accounts disabled. See $($report.CsvPath)"
}

$lockedText = 'LockedOut was not available on the account object. This script does not unlock the account.'
if ($null -ne $user.PSObject.Properties['LockedOut'] -and $null -ne $user.LockedOut) {
    $lockedText = "LockedOut=$($user.LockedOut). This script does not unlock the account."
}

$action = "Reset the password for $sam and require a change at next logon. $lockedText Request: $note"
if (-not $PSCmdlet.ShouldProcess($sam, $action)) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'WhatIf' -Detail $action
    Write-Output "WhatIf: no password was changed for $sam."
    Write-Output "Report: $($report.CsvPath)"
    return
}

$supplied = $TemporaryPassword
if (-not $PSBoundParameters.ContainsKey('TemporaryPassword')) {
    $supplied = Read-Host -Prompt "Temporary password for $sam. They must change it at next logon. It is not saved to a file." -AsSecureString
}
$secret = Get-LabTemporaryPassword -TemporaryPassword $supplied -MinimumLength $MinimumPasswordLength

Set-ADAccountPassword -Identity $sam -Reset -NewPassword $secret -Confirm:$false -ErrorAction Stop
Set-ADUser -Identity $sam -ChangePasswordAtLogon $true -Confirm:$false -ErrorAction Stop

Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Reset' -Detail 'Password reset. Change at next logon. Temporary password was not written to this report.'
Write-Output "Password reset for $sam. The user must change it at next logon."
Write-Output $lockedText
Write-Output 'The temporary password was not written to the log or the CSV report.'
Write-Output "Report: $($report.CsvPath)"
Write-Output "Log: $($report.LogPath)"
