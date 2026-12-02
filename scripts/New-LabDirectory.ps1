#Requires -Version 5.1
<#
.SYNOPSIS
    Creates the lab OUs and security groups from CSV files.

.DESCRIPTION
    Builds the corp.contoso.local directory layout. OU rows are created in file
    order, parents first. Group rows are created next, then each group is nested
    into the groups named in MemberOf (AGDLP: a global role group is added to a
    domain local resource group). Existing OUs and groups are skipped.
    -WhatIf reads the CSVs and writes a report. It does not create or nest anything.
    There is no password in these files.

.PARAMETER OuCsvPath
    CSV with columns Name and ParentDn. ParentDn is the domain DN or an OU DN.

.PARAMETER GroupCsvPath
    CSV with columns Name, GroupScope, GroupCategory, Path, MemberOf.
    MemberOf is a semicolon-separated list of groups this group should join.
    Leave it empty for resource groups that sit at the end of AGDLP.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report. The default is the repo reports folder.

.EXAMPLE
    .\New-LabDirectory.ps1 -OuCsvPath .\samples\ous.csv -GroupCsvPath .\samples\groups.csv -WhatIf

.EXAMPLE
    .\New-LabDirectory.ps1 -OuCsvPath .\samples\ous.csv -GroupCsvPath .\samples\groups.csv

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    An AI coding assistant drafted this script. Run it on the lab domain controller.

.OUTPUTS
    A summary, a CSV report, and a text log.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [string] $OuCsvPath = '',

    [string] $GroupCsvPath = '',

    [string] $ReportDirectory = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

if ([string]::IsNullOrWhiteSpace($OuCsvPath) -and [string]::IsNullOrWhiteSpace($GroupCsvPath)) {
    throw 'Pass -OuCsvPath, -GroupCsvPath, or both.'
}

function Test-LabSimpleName {
    param([string] $Name)
    if ([string]::IsNullOrWhiteSpace($Name)) {
        return $false
    }
    return ($Name.Trim() -match '^[A-Za-z][A-Za-z0-9-]{0,63}$')
}

function Read-LabCsv {
    param(
        [string] $Path,
        [string[]] $Required
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "CSV not found: $Path"
    }
    $headerLine = Get-Content -LiteralPath $Path -TotalCount 1
    if ([string]::IsNullOrWhiteSpace($headerLine)) {
        throw "The CSV is empty: $Path"
    }
    $headers = @($headerLine.Trim().TrimStart([char]0xFEFF) -split ',' | ForEach-Object { $_.Trim().Trim('"') })
    if (@($headers | Where-Object { $_ -in @('Password', 'TemporaryPassword') }).Count -gt 0) {
        throw "The CSV must not contain a password column: $Path"
    }
    $missing = @($Required | Where-Object { $_ -notin $headers })
    if ($missing.Count -gt 0) {
        throw "The CSV is missing column(s): $($missing -join ', ')"
    }
    $imported = Import-Csv -LiteralPath $Path
    if ($null -eq $imported) {
        throw "The CSV has headers but no rows: $Path"
    }
    return @($imported)
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'New-LabDirectory'
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'Start' -Detail "WhatIf=$WhatIfPreference"

$ouRows = @()
$groupRows = @()
if (-not [string]::IsNullOrWhiteSpace($OuCsvPath)) {
    $ouRows = @(Read-LabCsv -Path $OuCsvPath -Required @('Name', 'ParentDn'))
}
if (-not [string]::IsNullOrWhiteSpace($GroupCsvPath)) {
    $groupRows = @(Read-LabCsv -Path $GroupCsvPath -Required @('Name', 'GroupScope', 'GroupCategory', 'Path', 'MemberOf'))
}

$commands = @('Get-ADOrganizationalUnit', 'New-ADOrganizationalUnit', 'Get-ADGroup', 'New-ADGroup', 'Add-ADGroupMember')
Assert-LabActiveDirectoryReady -CommandName $commands

$createdOu = 0
$skippedOu = 0
$createdGroup = 0
$skippedGroup = 0
$nested = 0
$errorCount = 0

foreach ($row in $ouRows) {
    $name = ([string] $row.Name).Trim()
    $parent = ([string] $row.ParentDn).Trim()
    if (-not (Test-LabSimpleName -Name $name)) {
        $errorCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'ValidationFailed' -Detail "OU name is not a simple lab name: $name"
        continue
    }
    if (-not (Test-LabContainerDn -DistinguishedName $parent)) {
        $errorCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'ValidationFailed' -Detail "ParentDn is not a domain or OU distinguished name: $parent"
        continue
    }
    $dn = "OU=$name,$parent"
    $existing = $null
    try {
        $existing = Get-ADOrganizationalUnit -Identity $dn -ErrorAction Stop
    }
    catch {
        $existing = $null
        Write-Verbose $_.Exception.Message
    }
    if ($null -ne $existing) {
        $skippedOu++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'SkippedExists' -Detail $dn
        continue
    }
    $action = "Create OU $dn"
    if (-not $PSCmdlet.ShouldProcess($dn, $action)) {
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'WhatIf' -Detail $action
        continue
    }
    try {
        New-ADOrganizationalUnit -Name $name -Path $parent -ProtectedFromAccidentalDeletion $true -Confirm:$false -ErrorAction Stop
        $createdOu++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'OuCreated' -Detail $dn
    }
    catch {
        $errorCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'Error' -Detail $_.Exception.Message
    }
}

foreach ($row in $groupRows) {
    $name = ([string] $row.Name).Trim()
    $scope = ([string] $row.GroupScope).Trim()
    $category = ([string] $row.GroupCategory).Trim()
    $path = ([string] $row.Path).Trim()
    if (-not (Test-LabSimpleName -Name $name)) {
        $errorCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'ValidationFailed' -Detail 'Group name is not a simple lab name.'
        continue
    }
    if ($scope -notin @('Global', 'DomainLocal', 'Universal')) {
        $errorCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'ValidationFailed' -Detail "GroupScope must be Global, DomainLocal, or Universal. Got: $scope"
        continue
    }
    if ($category -notin @('Security', 'Distribution')) {
        $errorCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'ValidationFailed' -Detail "GroupCategory must be Security or Distribution. Got: $category"
        continue
    }
    if (-not (Test-LabDistinguishedName -DistinguishedName $path)) {
        $errorCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'ValidationFailed' -Detail "Path is not an OU distinguished name: $path"
        continue
    }
    $existingGroup = $null
    try {
        $existingGroup = Get-ADGroup -Identity $name -ErrorAction Stop
    }
    catch {
        $existingGroup = $null
        Write-Verbose $_.Exception.Message
    }
    if ($null -ne $existingGroup) {
        $skippedGroup++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'SkippedExists' -Detail 'Group already exists.'
        continue
    }
    $action = "Create $scope $category group $name in $path"
    if (-not $PSCmdlet.ShouldProcess($name, $action)) {
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'WhatIf' -Detail $action
        continue
    }
    try {
        New-ADGroup -Name $name -SamAccountName $name -GroupScope $scope -GroupCategory $category -Path $path -Description 'Lab AGDLP group.' -Confirm:$false -ErrorAction Stop
        $createdGroup++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'GroupCreated' -Detail $action
    }
    catch {
        $errorCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'Error' -Detail $_.Exception.Message
    }
}

foreach ($row in $groupRows) {
    $name = ([string] $row.Name).Trim()
    $memberOfRaw = ([string] $row.MemberOf).Trim()
    if ([string]::IsNullOrWhiteSpace($memberOfRaw)) {
        continue
    }
    $targets = @($memberOfRaw -split ';' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    foreach ($target in $targets) {
        if (-not (Test-LabSimpleName -Name $target)) {
            $errorCount++
            Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'ValidationFailed' -Detail "MemberOf is not a simple group name: $target"
            continue
        }
        $action = "Add $name to $target"
        if (-not $PSCmdlet.ShouldProcess($name, $action)) {
            Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'WhatIf' -Detail $action
            continue
        }
        try {
            Add-ADGroupMember -Identity $target -Members $name -Confirm:$false -ErrorAction Stop
            $nested++
            Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'Nested' -Detail $action
        }
        catch {
            $errorCount++
            Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $name -Action 'Error' -Detail $_.Exception.Message
        }
    }
}

$summary = "OuCreated=$createdOu; OuSkipped=$skippedOu; GroupCreated=$createdGroup; GroupSkipped=$skippedGroup; Nested=$nested; Errors=$errorCount"
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'Summary' -Detail $summary
Write-Output $summary
Write-Output "Report: $($report.CsvPath)"
if ($errorCount -gt 0) {
    throw "New-LabDirectory finished with $errorCount error(s). See $($report.CsvPath)"
}
