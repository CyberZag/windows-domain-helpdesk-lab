# Group Policy design

Lab, not production. Fictional domain `corp.contoso.local`.

Policy is linked to the smallest OU that should get it. Password policy for the domain stays on the domain root. A password GPO linked only to a department OU does not replace the domain password policy. Admin passwords use a fine-grained password policy, not a second domain policy.

An AI coding assistant drafted this table. Settings below are the settings this lab is built with. Command output and screenshots go in the evidence blocks.

## GPO table

| Name | Linked to | Settings | Purpose |
| --- | --- | --- | --- |
| Lab-Password-Policy | `DC=corp,DC=contoso,DC=local` (enforced) | Length 14, complexity on, history 24, max age 90 days, min age 1 day, lockout 5, lockout duration 15 minutes, observation window 15 minutes | Baseline for standard users |
| Lab-Admin-PSO | not a GPO. Fine-grained policy `PSO-Admins` | Length 16, history 24, max age 60 days, lockout 5, no reversible encryption. Applied to `Role-Tier0-Admins`, `Role-Tier1-Admins`, `Role-Tier2-Admins` | Stricter secrets for admin accounts |
| Lab-Drive-Map-TOR | `OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local` | Map `\\dc01\Company` to `S:`, reconnect | Staff share for the head office |
| Lab-Home-Drive-TOR | same Users OU | Map the user's home folder to `H:` if the preference is used in addition to the AD attribute | Home folder |
| Lab-Printer-TOR | same Users OU | Deploy `\\dc01\LabPrinter` | Printer for people who should have it. Security filtering can limit this to `Role-Helpdesk` |
| Lab-Desktop-Lockdown | `OU=Users,OU=TOR,...` and the OTT Users OU | Prohibit Control Panel and PC settings. Do not apply to the Admin OU | Baseline for standard users |
| Lab-Screen-Lock | same user OUs | Screen saver on, password on resume, timeout 600 seconds | Unattended workstation |
| Lab-Windows-Update | `OU=Workstations,OU=Computers,OU=TOR,...` and OTT workstations | Configure Automatic Updates, scheduled install. No WSUS server is assumed in this lab unless I add one later | Clients patch |
| Lab-Firewall-Baseline | `OU=Computers,OU=TOR,...` and OTT computers | Domain profile on. Inbound default block. Allow the groups the client needs (file and print where required) | Host firewall |
| Lab-Name-Resolution | same computer OUs | Turn off LLMNR (Turn off multicast name resolution: Enabled). Turn off NetBIOS over TCP/IP via the preference or DHCP option | Reduce name-resolution poisoning |
| Lab-Audit-Policy | domain root | Advanced audit: logon success and failure, account lockout, account management, directory service changes, privilege use | Feed for a SIEM if I add a collector |
| Lab-LAPS | `OU=Workstations,...` under each site | Windows LAPS enabled, password length 14 or more, complexity on. Do not link this to domain controllers | Unique local admin password per PC |
| Lab-Security-Baseline | workstations, and a separate copy or filter for servers | Local admin restriction, anonymous SID translation disabled, guest disabled. I start from the Microsoft security baseline and record every setting I change | Known-good client and server stance |
| Lab-Tier0-Logon | `OU=Tier0,OU=Admin,OU=Corp,...` and Domain Controllers | Deny tier 1 and tier 2 accounts logon rights on domain controllers. Allow tier 0 | Keep workstation admins off the DCs |

OTT gets the same user and computer GPOs linked to the OTT OUs when that site is in use. I do not link a TOR drive map to OTT.

Security filtering: authenticated users can read a GPO. Apply is removed for a group only when I mean to exclude them. A common lab fault is removing Authenticated Users Read, which stops the GPO for everyone. Ticket 06 is that case.

## Commands

Create and link. Run these on `dc01`. `-WhatIf` is not on `New-GPO`. Read the name before you press enter.

```powershell
Import-Module GroupPolicy
New-GPO -Name "Lab-Password-Policy"
New-GPLink -Name "Lab-Password-Policy" -Target "DC=corp,DC=contoso,DC=local" -Enforced Yes
New-GPO -Name "Lab-Drive-Map-TOR"
New-GPLink -Name "Lab-Drive-Map-TOR" -Target "OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local"
```

Repeat `New-GPO` and `New-GPLink` for each row in the table. The link target is the OU in that row.

Fine-grained policy for admins:

```powershell
New-ADFineGrainedPasswordPolicy -Name "PSO-Admins" -Precedence 10 -MinPasswordLength 16 -PasswordHistoryCount 24 -ComplexityEnabled $true -ReversibleEncryptionEnabled $false -LockoutThreshold 5 -LockoutDuration 00:15:00 -LockoutObservationWindow 00:15:00 -MaxPasswordAge 60.00:00:00 -MinPasswordAge 1.00:00:00
Add-ADFineGrainedPasswordPolicySubject -Identity "PSO-Admins" -Subjects "Role-Tier0-Admins","Role-Tier1-Admins","Role-Tier2-Admins"
Get-ADUserResultantPasswordPolicy -Identity a.okonkwo.t2
```

There is no password value in those commands.

Back up after the GPOs exist:

```powershell
.\scripts\Backup-LabGpo.ps1 -BackupDirectory C:\Lab\gpo-backups -WhatIf
.\scripts\Backup-LabGpo.ps1 -BackupDirectory C:\Lab\gpo-backups
```

Report one GPO to HTML when I want a file I can read offline:

```powershell
Get-GPOReport -Name "Lab-Password-Policy" -ReportType Html -Path .\reports\Lab-Password-Policy.html
```

`reports/` is gitignored. I read the HTML before I copy any of it into a ticket.

## Verify

On the client, as the user who should get the policy (a standard Helpdesk or Staff account, not a local administrator who is exempt from user policy):

```text
gpupdate /force
gpresult /r
gpresult /h C:\Lab\gpresult.html
```

`rsop.msc` is the same data in a console. I use `gpresult /r` first because I can paste it.

What I look for, without pretending a particular run:

- The GPO name is under Applied, not Denied
- The drive letter is present if this user should have the share
- A denied GPO lists the reason (security filtering, WMI, empty, or inaccessible)

### Evidence: gpresult /r

```text
[output]
```

Screenshot: `docs/screenshots/09-gpresult.png`

### Evidence: resultant password policy for a standard user and for a tier 2 admin

```text
[output]
```

Screenshot: `docs/screenshots/password-policy.png`
