#Requires -Version 5.1
<#
.SYNOPSIS
    Grants help-desk reset and unlock rights on one user OU.

.DESCRIPTION
    Runs dsacls so a group can reset passwords, write pwdLastSet, and write
    lockoutTime on user objects in one OU. That is the help-desk set: reset,
    force a change at next logon, and unlock. The script refuses an OU under
    Admin, Service, or Tier0 so those accounts stay out of help-desk reach.
    -WhatIf prints the three dsacls lines and does not run them.

.PARAMETER OuDn
    Distinguished name of the user OU, for example
    OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local

.PARAMETER Group
    Group that receives the rights. The lab group is Role-ServiceDesk.
    Put tier-2 admin accounts in that group, not standard user accounts.

.PARAMETER DomainNetbios
    NetBIOS domain name. The default is CORP.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report.

.EXAMPLE
    .\Grant-LabOuDelegation.ps1 -OuDn 'OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local' -Group Role-ServiceDesk -WhatIf

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    Confirm the OU before you answer the prompt. Do not point this at tier 0.

.OUTPUTS
    The dsacls lines, a CSV report, and a text log.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $OuDn,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $Group,

    [ValidatePattern('^[A-Za-z][A-Za-z0-9-]{0,14}$')]
    [string] $DomainNetbios = 'CORP',

    [string] $ReportDirectory = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

$dn = $OuDn.Trim()
$groupName = $Group.Trim()
if (-not (Test-LabDistinguishedName -DistinguishedName $dn)) {
    throw "OuDn does not look like an OU distinguished name."
}
if ($groupName -notmatch '^[A-Za-z][A-Za-z0-9-]{0,63}$') {
    throw "Group is not a simple lab group name: $groupName"
}
if ($dn -match '(?i)(,|^)OU=(Admin|Service|Tier0),') {
    throw "Refusing to delegate help-desk rights on $dn. Admin, service, and tier 0 OUs are out of scope."
}

$aces = @(
    '{0}\{1}:CA;Reset Password;user' -f $DomainNetbios, $groupName
    '{0}\{1}:WP;pwdLastSet;user' -f $DomainNetbios, $groupName
    '{0}\{1}:WP;lockoutTime;user' -f $DomainNetbios, $groupName
)

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'Grant-LabOuDelegation'
Write-Output 'DELEGATION CHECK'
Write-Output "This grants $groupName reset, pwdLastSet, and lockoutTime on users in $dn."
Write-Output 'Stop if this OU holds admin accounts, service accounts, or tier 0.'

$action = "Delegate reset and unlock on $dn to $DomainNetbios\$groupName"
if (-not $PSCmdlet.ShouldProcess($dn, $action)) {
    foreach ($ace in $aces) {
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $groupName -Action 'WhatIf' -Detail "dsacls $dn /I:S /G $ace"
        Write-Output "dsacls `"$dn`" /I:S /G `"$ace`""
    }
    Write-Output "WhatIf: dsacls was not run."
    Write-Output "Report: $($report.CsvPath)"
    return
}

if (-not (Get-Command -Name 'dsacls' -ErrorAction SilentlyContinue)) {
    throw 'dsacls was not found. Run this on the lab domain controller.'
}

$dsaclsCommand = Get-Command -Name 'dsacls' -ErrorAction Stop
foreach ($ace in $aces) {
    & dsacls $dn '/I:S' '/G' $ace
    if ($dsaclsCommand.CommandType -eq 'Application' -and $LASTEXITCODE -ne 0) {
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $groupName -Action 'Error' -Detail "dsacls exit $LASTEXITCODE for $ace"
        throw "dsacls failed with exit code $LASTEXITCODE for $ace"
    }
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $groupName -Action 'Delegated' -Detail $ace
    Write-Output "Applied $ace"
}

Write-Output "Report: $($report.CsvPath)"
