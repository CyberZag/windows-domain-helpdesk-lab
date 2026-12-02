#Requires -Version 5.1
<#
.SYNOPSIS
    Moves a lab user to another OU and updates role groups.

.DESCRIPTION
    The mover step. Changes the OU, adds role groups, and removes role groups.
    It does not disable the account and it does not remove Domain Users.
    Prints an identity reminder because a move changes what policy and access
    the person gets. -WhatIf writes the plan and changes nothing.

.PARAMETER Identity
    SamAccountName, for example b.singh.

.PARAMETER TargetOU
    OU the account should land in.

.PARAMETER AddGroup
    Role groups to add. Optional.

.PARAMETER RemoveGroup
    Role groups to remove. Optional. Domain Users is refused.

.PARAMETER RequestNote
    One line, usually the ticket number. Do not put a password here.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report.

.EXAMPLE
    .\Move-LabUser.ps1 -Identity b.singh -TargetOU 'OU=Helpdesk,OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local' -AddGroup Role-Helpdesk -RemoveGroup Role-Finance -RequestNote 'Ticket 13' -WhatIf

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.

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
    [string] $TargetOU,

    [string[]] $AddGroup = @(),

    [string[]] $RemoveGroup = @(),

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $RequestNote,

    [string] $ReportDirectory = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

Write-Output (Get-LabIdentityReminder)

$sam = $Identity.Trim()
$target = $TargetOU.Trim()
$note = $RequestNote.Trim()
if (-not (Test-LabSamAccountName -SamAccountName $sam)) {
    throw "Identity '$sam' is not a lab SamAccountName."
}
if (-not (Test-LabDistinguishedName -DistinguishedName $target)) {
    throw "TargetOU does not look like an OU distinguished name."
}
if (-not (Test-LabRequestNote -RequestNote $note)) {
    throw 'RequestNote must be a single line of 1 to 200 characters. Do not put a password in RequestNote.'
}

$add = @($AddGroup | ForEach-Object { ([string] $_).Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
$remove = @($RemoveGroup | ForEach-Object { ([string] $_).Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
foreach ($name in @($add + $remove)) {
    if ($name -notmatch '^[A-Za-z][A-Za-z0-9-]{0,63}$') {
        throw "Group is not a simple lab group name: $name"
    }
    if ($name -eq 'Domain Users') {
        throw 'Domain Users is the primary group and is not removed by this script.'
    }
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Move-LabUser'
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Request' -Detail $note
Assert-LabActiveDirectoryReady -CommandName @('Get-ADUser', 'Move-ADObject', 'Add-ADGroupMember', 'Remove-ADGroupMember')

$user = $null
try {
    $user = Get-ADUser -Identity $sam -Properties DistinguishedName -ErrorAction Stop
}
catch {
    $user = $null
    Write-Verbose $_.Exception.Message
}
if ($null -eq $user) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'NotFound' -Detail 'No matching account. No change was made.'
    throw "No account found for '$sam'. No change was made."
}

$parent = Get-LabParentDistinguishedName -DistinguishedName ([string] $user.DistinguishedName)
$needsMove = -not (Test-LabSameDistinguishedName -Left $parent -Right $target)
$addList = if ($add.Count -eq 0) { '(none)' } else { $add -join ', ' }
$removeList = if ($remove.Count -eq 0) { '(none)' } else { $remove -join ', ' }
$action = "Move=$needsMove to $target; Add=$addList; Remove=$removeList"
if (-not $PSCmdlet.ShouldProcess($sam, $action)) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'WhatIf' -Detail $action
    Write-Output "WhatIf: $sam was not moved or changed."
    Write-Output "Report: $($report.CsvPath)"
    return
}

if ($needsMove) {
    Move-ADObject -Identity ([string] $user.DistinguishedName) -TargetPath $target -Confirm:$false -ErrorAction Stop
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Moved' -Detail $target
}
else {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'AlreadyInOu' -Detail $target
}
foreach ($name in $add) {
    Add-ADGroupMember -Identity $name -Members $sam -Confirm:$false -ErrorAction Stop
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'GroupAdded' -Detail $name
}
foreach ($name in $remove) {
    Remove-ADGroupMember -Identity $name -Members $sam -Confirm:$false -ErrorAction Stop
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'GroupRemoved' -Detail $name
}
Write-Output "Mover recorded for $sam."
Write-Output "Report: $($report.CsvPath)"
