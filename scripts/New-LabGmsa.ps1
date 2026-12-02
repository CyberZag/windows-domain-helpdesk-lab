#Requires -Version 5.1
<#
.SYNOPSIS
    Creates a group managed service account in the lab.

.DESCRIPTION
    gMSA is the service account type this lab uses when the task can retrieve
    a managed password. There is no password parameter. The KDS root key is
    created with an effective time 10 hours in the past so the lab can use the
    key in the same session. That shortcut is for this lab forest only.
    -WhatIf does not create the key or the account.

.PARAMETER Name
    Account name starting with gmsa-, for example gmsa-backup.

.PARAMETER DnsHostName
    DNS name ending in .corp.contoso.local.

.PARAMETER AllowedPrincipal
    Computer or group allowed to retrieve the managed password, for example TOR-SV001$.
    This is an account name, not a password.

.PARAMETER Path
    OU for the account. The lab OU is OU=gMSA,OU=Service,OU=Corp,DC=corp,DC=contoso,DC=local.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report.

.EXAMPLE
    .\New-LabGmsa.ps1 -Name gmsa-backup -DnsHostName gmsa-backup.corp.contoso.local -AllowedPrincipal 'TOR-SV001$' -Path 'OU=gMSA,OU=Service,OU=Corp,DC=corp,DC=contoso,DC=local' -WhatIf

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    Do not use the 10-hour KDS shortcut in a forest you do not own.

.OUTPUTS
    A short result, a CSV report, and a text log.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $Name,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $DnsHostName,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $AllowedPrincipal,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $Path,

    [string] $ReportDirectory = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

$account = $Name.Trim()
$dns = $DnsHostName.Trim()
$principal = $AllowedPrincipal.Trim()
$ou = $Path.Trim()
if ($account -notmatch '^gmsa-[a-z0-9-]{1,20}$') {
    throw "Name must look like gmsa-backup. Got: $account"
}
if ($dns -notmatch '^[a-z0-9.-]+\.corp\.contoso\.local$') {
    throw "DnsHostName must end with .corp.contoso.local. Got: $dns"
}
if ($principal -notmatch '^[A-Za-z][A-Za-z0-9$.-]{0,62}$') {
    throw "PrincipalsAllowedToRetrieveManagedPassword is not a simple computer or group name."
}
if (-not (Test-LabDistinguishedName -DistinguishedName $ou)) {
    throw "Path does not look like an OU distinguished name."
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'New-LabGmsa'
Assert-LabActiveDirectoryReady -CommandName @('Add-KdsRootKey', 'New-ADServiceAccount')

$action = "Create gMSA $account in $ou for $principal. KDS root key effective time is 10 hours ago (lab forest only)."
if (-not $PSCmdlet.ShouldProcess($account, $action)) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $account -Action 'WhatIf' -Detail $action
    Write-Output "WhatIf: $account was not created."
    Write-Output "Report: $($report.CsvPath)"
    return
}

$effective = (Get-Date).AddHours(-10)
Add-KdsRootKey -EffectiveTime $effective -ErrorAction Stop
New-ADServiceAccount -Name $account -DNSHostName $dns -PrincipalsAllowedToRetrieveManagedPassword $principal -Path $ou -Confirm:$false -ErrorAction Stop
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $account -Action 'Created' -Detail "Dns=$dns; Principal=$principal. No password was set or stored."
Write-Output "Created gMSA $account. No password was stored."
Write-Output "Report: $($report.CsvPath)"
