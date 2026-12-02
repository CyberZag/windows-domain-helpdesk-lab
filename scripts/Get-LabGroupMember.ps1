#Requires -Version 5.1
<#
.SYNOPSIS
    Writes a report of lab group membership.

.DESCRIPTION
    Lists direct members of one group, or of every group under a search base.
    This script only reads. Use it to check AGDLP nesting: people sit in Role-
    groups, and Role- groups sit in Res- groups.

.PARAMETER Group
    Optional group name, for example Role-Helpdesk. When omitted, every group
    under SearchBase is listed.

.PARAMETER SearchBase
    OU that holds the groups to list. The default is the lab Groups OU.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report.

.EXAMPLE
    .\Get-LabGroupMember.ps1 -Group Role-Helpdesk

.EXAMPLE
    .\Get-LabGroupMember.ps1 -SearchBase 'OU=Resources,OU=Groups,OU=Corp,DC=corp,DC=contoso,DC=local'

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    Read-only.

.OUTPUTS
    One object per member. An empty group is a report row and no member object.
#>
[CmdletBinding()]
param(
    [string] $Group = '',

    [string] $SearchBase = 'OU=Groups,OU=Corp,DC=corp,DC=contoso,DC=local',

    [string] $ReportDirectory = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

$groupName = $Group.Trim()
$searchDn = $SearchBase.Trim()
if (-not [string]::IsNullOrWhiteSpace($groupName) -and $groupName -notmatch '^[A-Za-z][A-Za-z0-9-]{0,63}$') {
    throw "Group is not a simple lab group name: $groupName"
}
if (-not (Test-LabDistinguishedName -DistinguishedName $searchDn)) {
    throw "SearchBase does not look like an OU distinguished name."
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Get-LabGroupMember'
Assert-LabActiveDirectoryReady -CommandName @('Get-ADGroup', 'Get-ADGroupMember')

if (-not [string]::IsNullOrWhiteSpace($groupName)) {
    $one = Get-ADGroup -Identity $groupName -ErrorAction Stop
    $groups = @($one)
}
else {
    $listed = Get-ADGroup -Filter '*' -SearchBase $searchDn -ErrorAction Stop
    if ($null -eq $listed) {
        $groups = @()
    }
    else {
        $groups = @($listed)
    }
}

$memberCount = 0
foreach ($item in $groups) {
    $sam = [string] $item.SamAccountName
    $members = Get-ADGroupMember -Identity $sam -ErrorAction Stop
    if ($null -eq $members) {
        $memberList = @()
    }
    else {
        $memberList = @($members)
    }
    if ($memberList.Count -eq 0) {
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Empty' -Detail 'No direct members.'
        continue
    }
    foreach ($member in $memberList) {
        $memberSam = ''
        $memberClass = ''
        if ($null -ne $member.PSObject.Properties['SamAccountName']) { $memberSam = [string] $member.SamAccountName }
        if ($null -ne $member.PSObject.Properties['objectClass']) { $memberClass = [string] $member.objectClass }
        $memberCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $sam -Action 'Member' -Detail "Member=$memberSam; Class=$memberClass"
        Write-Output ([pscustomobject]@{
                GroupSam   = $sam
                MemberSam  = $memberSam
                MemberClass = $memberClass
            })
    }
}

Write-Output "Groups: $($groups.Count). Direct members: $memberCount. Report: $($report.CsvPath)"
