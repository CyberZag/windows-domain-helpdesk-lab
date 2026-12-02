#Requires -Version 5.1
<#
.SYNOPSIS
    Disables a lab leaver, removes extra groups, and moves the account to a Disabled OU.

.DESCRIPTION
    Prints an identity-check reminder, then disables the account, removes every
    group except Domain Users, and moves the object to the Disabled OU you name.
    Domain Users is the primary group, so it is left in place. Running the script
    again is safe: steps that are already done are recorded and skipped.
    -WhatIf reads the account and the groups, writes a report, and changes nothing.
    Confirm the leaver request (ticket or manager) before you answer the prompt.

.PARAMETER Identity
    SamAccountName of the lab user, for example c.nguyen.

.PARAMETER DisabledOU
    Distinguished name of the OU that holds disabled accounts.
    Example: OU=Users,OU=Disabled,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local

.PARAMETER RequestNote
    One line that says why this person is leaving, usually the ticket number.
    Do not put a password here. It is written to the report.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report. The default is the reports folder
    at the root of this repo.

.EXAMPLE
    .\Disable-LabLeaver.ps1 -Identity c.nguyen -DisabledOU 'OU=Users,OU=Disabled,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local' -RequestNote 'Ticket 04' -WhatIf

    Lists the groups that would be removed and does not disable or move the account.

.EXAMPLE
    .\Disable-LabLeaver.ps1 -Identity c.nguyen -DisabledOU 'OU=Users,OU=Disabled,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local' -RequestNote 'Ticket 04'

    Asks you to confirm, then disables the account, removes extra groups, and moves it.

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    An AI coding assistant drafted this script. Run it yourself on the lab domain.
    This does not delete the account. Deleting users is out of scope for this lab.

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
    [string] $DisabledOU,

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
$disabledDn = $DisabledOU.Trim()
$note = $RequestNote.Trim()
if (-not (Test-LabSamAccountName -SamAccountName $sam)) {
    throw "Identity '$sam' is not a lab SamAccountName. Use 1-20 characters: a letter first, then letters, digits, dot, or hyphen."
}
if (-not (Test-LabDistinguishedName -DistinguishedName $disabledDn)) {
    throw "DisabledOU does not look like an OU distinguished name. Example: OU=Disabled,DC=corp,DC=contoso,DC=local"
}
if (-not (Test-LabRequestNote -RequestNote $note)) {
    throw 'RequestNote must be a single line of 1 to 200 characters. Do not put a password in RequestNote.'
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Disable-LabLeaver'
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Reminder' -Detail 'Identity reminder was shown. Confirm the leaver request before relying on this change.'
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Request' -Detail $note

Assert-LabActiveDirectoryReady -CommandName @(
    'Get-ADUser'
    'Get-ADPrincipalGroupMembership'
    'Disable-ADAccount'
    'Remove-ADGroupMember'
    'Move-ADObject'
)

$user = $null
try {
    $user = Get-ADUser -Identity $sam -Properties Enabled, DistinguishedName -ErrorAction Stop
}
catch {
    $user = $null
    Write-Verbose $_.Exception.Message
}
if ($null -eq $user) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'NotFound' -Detail 'No matching account. No change was made.'
    throw "No account found for '$sam'. No change was made. See $($report.CsvPath)"
}
if ($null -eq $user.PSObject.Properties['DistinguishedName'] -or [string]::IsNullOrWhiteSpace([string] $user.DistinguishedName)) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Error' -Detail 'DistinguishedName was not returned. No change was made.'
    throw "Could not read DistinguishedName for '$sam'. No change was made. See $($report.CsvPath)"
}

$rawGroups = Get-ADPrincipalGroupMembership -Identity $sam -ErrorAction Stop
if ($null -eq $rawGroups) {
    $groups = @()
}
else {
    $groups = @($rawGroups)
}

$removable = New-Object -TypeName System.Collections.Generic.List[object]
foreach ($group in $groups) {
    if ($null -eq $group) {
        continue
    }
    $groupSam = ''
    if ($null -ne $group.PSObject.Properties['SamAccountName']) {
        $groupSam = [string] $group.SamAccountName
    }
    if ($groupSam -eq 'Domain Users') {
        continue
    }
    $removable.Add($group)
}

$enabled = $false
if ($null -ne $user.PSObject.Properties['Enabled'] -and $null -ne $user.Enabled) {
    $enabled = [bool] $user.Enabled
}
$parent = Get-LabParentDistinguishedName -DistinguishedName ([string] $user.DistinguishedName)
$alreadyThere = Test-LabSameDistinguishedName -Left $parent -Right $disabledDn
$needsDisable = $enabled
$needsMove = -not $alreadyThere
$needsGroups = ($removable.Count -gt 0)

if ($removable.Count -eq 0) {
    $groupList = '(none)'
}
else {
    $names = New-Object -TypeName System.Collections.Generic.List[string]
    foreach ($group in $removable) {
        $names.Add([string] $group.SamAccountName)
    }
    $groupList = $names -join ', '
}

if (-not $needsDisable -and -not $needsMove -and -not $needsGroups) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'AlreadyComplete' -Detail 'Account is already disabled, already in the Disabled OU, and only in Domain Users.'
    Write-Output "Account '$sam' is already offboarded. No change was made."
    Write-Output "Report: $($report.CsvPath)"
    return
}

$action = "Disable $sam, remove groups $groupList, move to $disabledDn. Request: $note"
if (-not $PSCmdlet.ShouldProcess($sam, $action)) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'WhatIf' -Detail $action
    Write-Output "WhatIf: $sam was not disabled, moved, or removed from groups."
    Write-Output "Report: $($report.CsvPath)"
    return
}

try {
    if ($needsDisable) {
        Disable-ADAccount -Identity $sam -Confirm:$false -ErrorAction Stop
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Disabled' -Detail 'Account disabled.'
    }
    else {
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'AlreadyDisabled' -Detail 'Account was already disabled.'
    }

    foreach ($group in $groups) {
        if ($null -eq $group) {
            continue
        }
        $groupSam = [string] $group.SamAccountName
        if ($groupSam -eq 'Domain Users') {
            Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'SkippedPrimaryGroup' -Detail 'Domain Users is the primary group and was left in place.'
        }
    }

    foreach ($group in $removable) {
        $groupSam = [string] $group.SamAccountName
        $groupDn = [string] $group.DistinguishedName
        if ([string]::IsNullOrWhiteSpace($groupDn)) {
            throw "Group '$groupSam' has no distinguished name, so it was not removed."
        }
        Remove-ADGroupMember -Identity $groupDn -Members $sam -Confirm:$false -ErrorAction Stop
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'GroupRemoved' -Detail "Removed from $groupSam."
    }

    if ($needsMove) {
        Move-ADObject -Identity ([string] $user.DistinguishedName) -TargetPath $disabledDn -Confirm:$false -ErrorAction Stop
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Moved' -Detail "Moved to $disabledDn."
    }
    else {
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'AlreadyInDisabledOu' -Detail 'Account is already in the Disabled OU.'
    }
}
catch {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Error' -Detail $_.Exception.Message
    throw "Offboarding '$sam' did not finish. Read the report before you run it again. $($_.Exception.Message) See $($report.CsvPath)"
}

Write-Output "Offboarding recorded for $sam. The account was not deleted."
Write-Output "Report: $($report.CsvPath)"
Write-Output "Log: $($report.LogPath)"
