#Requires -Version 5.1
<#
.SYNOPSIS
    Creates lab Active Directory users from a CSV of new hires.

.DESCRIPTION
    Reads a CSV of fictional users, checks each row, and creates enabled
    accounts in one OU. You type a temporary password when the script asks.
    The password is not stored in this file, the log, or the CSV report.
    Each new account must change that password at the next logon.
    The script adds the global role group for the department. Helpdesk maps
    to Role-Helpdesk, Finance maps to Role-Finance, and Staff maps to Role-Staff.
    Resource groups are not assigned here. AGDLP nesting is in samples/groups.csv.
    Accounts that already exist are left unchanged. If any row in the CSV
    is invalid, or a required group is missing, no account is created.
    -WhatIf reads Active Directory and writes a report. It does not create
    accounts, and it does not ask for a password.

.PARAMETER CsvPath
    Path to the new-hire CSV. Required columns: SamAccountName, GivenName,
    Surname, Department, Title, UserPrincipalName. Do not add a password column.

.PARAMETER TargetOU
    Distinguished name of the OU that will hold the new accounts.
    Example: OU=Helpdesk,OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local

.PARAMETER DepartmentGroupMap
    Optional hashtable of department name to one or more group names.
    When omitted, the Helpdesk, Finance, and Staff map above is used.

.PARAMETER ReportDirectory
    Folder for the log and the CSV report. The default is the reports folder
    at the root of this repo. The folder is created if it is missing.
    reports/ is gitignored so a run is not committed by accident.

.PARAMETER TemporaryPassword
    SecureString temporary password. When omitted, the script prompts once,
    and only if at least one account would be created. -WhatIf does not prompt.
    The same temporary password is used for every new account in this run.
    Each person must change it at the next logon.

.PARAMETER MinimumPasswordLength
    Minimum length accepted by this script. The default is 8 so a short lab
    secret is rejected before it reaches Active Directory. The domain password
    policy for this lab is 14 characters, and the admin fine-grained policy is
    16. Pass 14 or 16 on the domain controller so the script matches that policy.

.PARAMETER UpnSuffix
    Domain suffix required on each UserPrincipalName. The default is the
    fictional lab domain corp.contoso.local.

.EXAMPLE
    .\New-LabUser.ps1 -CsvPath .\samples\new-hires.csv -TargetOU 'OU=Helpdesk,OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local' -WhatIf

    Checks the CSV and the lab directory, writes a report, and does not create users.

.EXAMPLE
    .\New-LabUser.ps1 -CsvPath .\samples\new-hires.csv -TargetOU 'OU=Helpdesk,OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local'

    Prompts for one temporary password and creates any accounts that are not already there.

.NOTES
    Lab, not production. Fictional domain corp.contoso.local.
    An AI coding assistant drafted this script. Run it yourself on the lab domain.
    Requires the ActiveDirectory module. On the lab domain controller, AD DS installs it.
    Run -WhatIf before a real onboarding run.

.OUTPUTS
    Summary text, plus a CSV report and a text log. The password is not in either file.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $CsvPath,

    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $TargetOU,

    [hashtable] $DepartmentGroupMap,

    [string] $ReportDirectory = '',

    [securestring] $TemporaryPassword,

    [ValidateRange(8, 128)]
    [int] $MinimumPasswordLength = 8,

    [ValidatePattern('^[A-Za-z0-9.-]+\.[A-Za-z]{2,}$')]
    [string] $UpnSuffix = 'corp.contoso.local'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'LabCommon.psm1'
Import-Module -Name $modulePath -Force

if (-not (Test-Path -LiteralPath $CsvPath -PathType Leaf)) {
    throw "CSV not found: $CsvPath"
}

$targetDn = $TargetOU.Trim()
if (-not (Test-LabDistinguishedName -DistinguishedName $targetDn)) {
    throw "TargetOU does not look like an OU distinguished name. Example: OU=Staff,DC=corp,DC=contoso,DC=local"
}

$reportRoot = Resolve-LabReportDirectory -ReportDirectory $ReportDirectory
$report = Get-LabReportPath -ReportDirectory $reportRoot -Prefix 'New-LabUser'
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'Start' -Detail "WhatIf=$WhatIfPreference; TargetOU=$targetDn"

# Check the spreadsheet before any directory lookup. A bad file must not create accounts.
$headerLine = Get-Content -LiteralPath $CsvPath -TotalCount 1
if ([string]::IsNullOrWhiteSpace($headerLine)) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'BadHeader' -Detail 'The CSV is empty.'
    throw "The CSV is empty. No accounts were created. See $($report.CsvPath)"
}
if ($headerLine.Contains(';') -and -not $headerLine.Contains(',')) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'BadHeader' -Detail 'The CSV must be comma-separated.'
    throw "The CSV must be comma-separated. No accounts were created. See $($report.CsvPath)"
}

$headerText = $headerLine.Trim().TrimStart([char]0xFEFF)
$headers = @($headerText -split ',' | ForEach-Object { $_.Trim().Trim('"') })
$blocked = @($headers | Where-Object { $_ -in @('Password', 'TemporaryPassword', 'Pass') })
if ($blocked.Count -gt 0) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'BadHeader' -Detail 'The CSV has a password column. Remove it. The script asks for the password at runtime.'
    throw "The CSV must not contain a password column. No accounts were created. See $($report.CsvPath)"
}

$required = @('SamAccountName', 'GivenName', 'Surname', 'Department', 'Title', 'UserPrincipalName')
$missingHeaders = @($required | Where-Object { $_ -notin $headers })
if ($missingHeaders.Count -gt 0) {
    $missingList = $missingHeaders -join ', '
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'BadHeader' -Detail "Missing column(s): $missingList"
    throw "The CSV is missing column(s): $missingList. No accounts were created. See $($report.CsvPath)"
}

$imported = Import-Csv -LiteralPath $CsvPath
if ($null -eq $imported) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'BadHeader' -Detail 'The CSV has headers but no user rows.'
    throw "The CSV has headers but no user rows. No accounts were created. See $($report.CsvPath)"
}
$rows = @($imported)

$checked = New-Object -TypeName System.Collections.Generic.List[object]
$seen = @{}
foreach ($row in $rows) {
    $result = Test-LabNewHireRow -Row $row -DepartmentGroupMap $DepartmentGroupMap -UpnSuffix $UpnSuffix
    if ($result.IsValid) {
        $key = $result.SamAccountName.ToLowerInvariant()
        if ($seen.ContainsKey($key)) {
            $result.IsValid = $false
            $result.Error = 'Duplicate SamAccountName in this CSV. No accounts were created.'
            $result.Groups = $null
        }
        else {
            $seen[$key] = $true
        }
    }
    $checked.Add($result)
}

$invalid = @($checked | Where-Object { -not $_.IsValid })
if ($invalid.Count -gt 0) {
    foreach ($item in $invalid) {
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $item.SamAccountName -Action 'ValidationFailed' -Detail $item.Error
    }
    throw "The CSV has $($invalid.Count) invalid row(s). No accounts were created. See $($report.CsvPath)"
}

# Directory reads start here. Writes stay inside ShouldProcess, so -WhatIf cannot create a user.
Assert-LabActiveDirectoryReady -CommandName @(
    'Get-ADOrganizationalUnit'
    'Get-ADGroup'
    'Get-ADUser'
    'New-ADUser'
    'Set-ADUser'
    'Add-ADGroupMember'
)

$ou = $null
try {
    $ou = Get-ADOrganizationalUnit -Identity $targetDn -ErrorAction Stop
}
catch {
    $ou = $null
    Write-Verbose $_.Exception.Message
}
if ($null -eq $ou) {
    Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'OuNotFound' -Detail "Target OU was not found: $targetDn"
    throw "Target OU was not found: $targetDn. Create the OU before onboarding. See $($report.CsvPath)"
}

$neededGroups = New-Object -TypeName System.Collections.Generic.List[string]
foreach ($item in $checked) {
    foreach ($groupName in @($item.Groups)) {
        if ($neededGroups -notcontains $groupName) {
            $neededGroups.Add($groupName)
        }
    }
}
foreach ($groupName in $neededGroups) {
    $group = $null
    try {
        $group = Get-ADGroup -Identity $groupName -ErrorAction Stop
    }
    catch {
        $group = $null
        Write-Verbose $_.Exception.Message
    }
    if ($null -eq $group) {
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'GroupNotFound' -Detail "Security group '$groupName' was not found."
        throw "Security group '$groupName' was not found. Create it before onboarding. No accounts were created. See $($report.CsvPath)"
    }
}

$plan = New-Object -TypeName System.Collections.Generic.List[object]
foreach ($item in $checked) {
    # The SamAccountName check above rejects quotes and spaces, so this filter cannot be injected.
    $filter = "SamAccountName -eq '$($item.SamAccountName)'"
    $existing = Get-ADUser -Filter $filter -ErrorAction SilentlyContinue
    $plan.Add([pscustomobject]@{
            Item   = $item
            Exists = ($null -ne $existing)
        })
}

$toCreate = @($plan | Where-Object { -not $_.Exists })
$secret = $null
if ($toCreate.Count -gt 0 -and -not $WhatIfPreference) {
    # Ask here, in the script, so the password prompt is easy to find and easy to test.
    $supplied = $TemporaryPassword
    if (-not $PSBoundParameters.ContainsKey('TemporaryPassword')) {
        $supplied = Read-Host -Prompt 'Temporary password. The user must change it at next logon. It is not saved to a file.' -AsSecureString
    }
    $secret = Get-LabTemporaryPassword -TemporaryPassword $supplied -MinimumLength $MinimumPasswordLength
}

$created = 0
$skipped = 0
$whatIfCount = 0
$errorCount = 0

foreach ($entry in $plan) {
    $item = $entry.Item
    $groupList = @($item.Groups) -join ', '
    if ($entry.Exists) {
        $skipped++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $item.SamAccountName -Action 'SkippedExists' -Detail 'Account already exists. No change was made.'
        continue
    }

    $action = "Create enabled user $($item.SamAccountName) in $targetDn, require a password change at next logon, add groups: $groupList"
    if (-not $PSCmdlet.ShouldProcess($item.SamAccountName, $action)) {
        $whatIfCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $item.SamAccountName -Action 'WhatIf' -Detail $action
        continue
    }

    try {
        $displayName = '{0} {1}' -f $item.GivenName, $item.Surname
        $newParams = @{
            Name                  = $displayName
            DisplayName           = $displayName
            GivenName             = $item.GivenName
            Surname               = $item.Surname
            SamAccountName        = $item.SamAccountName
            UserPrincipalName     = $item.UserPrincipalName
            Department            = $item.Department
            Title                 = $item.Title
            Path                  = $targetDn
            AccountPassword       = $secret
            ChangePasswordAtLogon = $true
            Enabled               = $true
            Description           = 'Lab account. New hire script. Password change required at next logon.'
            Confirm               = $false
            ErrorAction           = 'Stop'
        }
        New-ADUser @newParams
        # Set the flag again so a password change is still required if New-ADUser did not apply it.
        Set-ADUser -Identity $item.SamAccountName -ChangePasswordAtLogon $true -Confirm:$false -ErrorAction Stop
        foreach ($groupName in @($item.Groups)) {
            Add-ADGroupMember -Identity $groupName -Members $item.SamAccountName -Confirm:$false -ErrorAction Stop
            Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $item.SamAccountName -Action 'GroupAdded' -Detail "Added to $groupName."
        }
        $created++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $item.SamAccountName -Action 'Created' -Detail 'User created. Temporary password was not written to this report.'
    }
    catch {
        $errorCount++
        Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -SamAccountName $item.SamAccountName -Action 'Error' -Detail $_.Exception.Message
        Write-Warning "Could not finish onboarding $($item.SamAccountName): $($_.Exception.Message)"
    }
}

$summary = "Created=$created; SkippedExisting=$skipped; WhatIf=$whatIfCount; Errors=$errorCount"
Write-LabReportRow -CsvPath $report.CsvPath -LogPath $report.LogPath -Action 'Summary' -Detail $summary
Write-Output $summary
Write-Output "Report: $($report.CsvPath)"
Write-Output "Log: $($report.LogPath)"
Write-Output 'The temporary password was not written to the report. Each new account must change it at next logon.'

if ($errorCount -gt 0) {
    throw "New-LabUser finished with $errorCount error(s). Read the report before you run it again. See $($report.CsvPath)"
}
