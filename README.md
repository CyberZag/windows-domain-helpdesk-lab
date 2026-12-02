Lab, not production. Fictional domain and users.

This is my Active Directory lab for `corp.contoso.local`. Contoso here is a fictional company with a Toronto site (TOR) and an Ottawa site (OTT) in the directory. The machines are a Windows Server domain controller, `dc01`, and one Windows 11 client. I use the lab the way I have built lab domains before: OU design, delegated help desk, Group Policy, joiner / mover / leaver, and the hardening I want to be able to explain for a security engineering internship.

An AI coding assistant drafted the scripts and these write-ups. Screenshots and command output belong in the evidence blocks. I do not put passwords, home addresses, or results I did not capture into this repo.

## What is in the lab

- Directory design, AGDLP groups, and tiered admin accounts: [docs/directory-design.md](docs/directory-design.md)
- Group Policy and the admin fine-grained password policy: [docs/group-policy.md](docs/group-policy.md)
- Joiner, mover, leaver, password reset, unlock, event 4740: [docs/lifecycle.md](docs/lifecycle.md)
- Logon failures, trust relationship, GPO, drive, printer: [docs/help-desk.md](docs/help-desk.md)
- Tiering, Protected Users, Kerberos and NTLM, LAPS, audit events, and how the design treats Kerberoasting, password spraying, and standing privilege: [docs/ad-hardening.md](docs/ad-hardening.md)
- VM build (AD DS, DNS, DHCP, domain join): [docs/lab-setup.md](docs/lab-setup.md)
- Ticket templates: [docs/tickets/](docs/tickets/README.md)
- Screenshots: [docs/screenshots/](docs/screenshots/README.md)

```text
+-------------------+          isolated switch          +----------------------+
| Windows 11 client |-----------------------------------| Windows Server 2022  |
| TOR-WS001         |   no route to the home LAN        | dc01                 |
| DHCP from dc01    |                                   | AD DS, DNS, DHCP     |
+-------------------+                                   | corp.contoso.local   |
                                                        +----------------------+
```

The client name in the diagram is the naming standard. The evidence block is where I record the name the machine actually has.

### Evidence

```text
[output]
```

## Skills this lab shows

In help-desk terms: create a user from a spreadsheet, put them in the right role group, set a home drive, reset a password and force a change at next logon, unlock an account after checking the caller, move someone between departments, disable a leaver and park the account, and write the ticket.

In directory terms: OUs by site and department, admin and service accounts kept off those OUs, AGDLP, delegation with `dsacls`, Group Policy including LAPS and auditing, gMSA instead of a shared service password.

In security terms: tier 0 / 1 / 2, Protected Users, AES-only Kerberos, NTLM restricted, and the event IDs I would forward if a SIEM were attached.

## How I run the scripts

On `dc01`, from this folder:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
Import-Module ActiveDirectory
Get-Help .\scripts\New-LabUser.ps1 -Full
```

`-WhatIf` first on anything that changes the directory. Reset, unlock, move, delegation, and gMSA also ask me to confirm. Reports go to `reports/`, which is gitignored. The temporary password is typed at a prompt and is not written into the report. I still read the report before I paste it into a ticket.

| Script | What it does |
| --- | --- |
| `New-LabDirectory.ps1` | Creates OUs and groups from `samples/ous.csv` and `samples/groups.csv`, then nests role groups into resource groups |
| `New-LabUser.ps1` | Creates a user in a department OU, adds the role group, requires a password change at next logon |
| `Set-LabUserHome.ps1` | Sets `H:` and `\\dc01\Home\<sam>` |
| `Move-LabUser.ps1` | Moves a user and swaps role groups |
| `Reset-LabUserPassword.ps1` | Resets a password after the identity reminder. Refuses a disabled account |
| `Unlock-LabUser.ps1` | Unlocks a locked account. Does nothing if it is not locked |
| `Disable-LabLeaver.ps1` | Disables, removes extra groups, moves to the Disabled OU |
| `Get-LabLockedOutUser.ps1` | Lists locked users. Read-only |
| `Get-LabStaleAccount.ps1` | Users and computers with no logon in N days. Read-only |
| `Get-LabPasswordExpiry.ps1` | Passwords expired or expiring soon. Read-only |
| `Get-LabGroupMember.ps1` | Direct group members. Read-only |
| `Grant-LabOuDelegation.ps1` | Reset, `pwdLastSet`, and `lockoutTime` on one user OU. Refuses Admin, Service, and Tier0 |
| `Backup-LabGpo.ps1` | Backs up GPOs to a folder |
| `New-LabGmsa.ps1` | Creates a gMSA. No password parameter |

Department to role group:

| Department | Role group the new-hire script adds |
| --- | --- |
| Helpdesk | `Role-Helpdesk` |
| Finance | `Role-Finance` |
| Staff | `Role-Staff` |

Those role groups are already members of the resource groups in `samples/groups.csv`. A new hire is not added straight onto the share ACL.

Examples:

```powershell
.\scripts\New-LabDirectory.ps1 -OuCsvPath .\samples\ous.csv -GroupCsvPath .\samples\groups.csv -WhatIf
.\scripts\New-LabUser.ps1 -CsvPath .\samples\new-hires.csv -TargetOU "OU=Helpdesk,OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" -WhatIf
.\scripts\Reset-LabUserPassword.ps1 -Identity a.okonkwo -RequestNote "Ticket 01" -WhatIf
.\scripts\Unlock-LabUser.ps1 -Identity b.singh -RequestNote "Ticket 02" -WhatIf
.\scripts\Disable-LabLeaver.ps1 -Identity c.nguyen -DisabledOU "OU=Users,OU=Disabled,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" -RequestNote "Ticket 04" -WhatIf
.\scripts\Grant-LabOuDelegation.ps1 -OuDn "OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" -Group Role-ServiceDesk -WhatIf
```

## Tests

Pester mocks the Active Directory and Group Policy commands, so the tests run without a domain. They check validation, `-WhatIf`, AGDLP nesting, and that a password is not stored. They are not a substitute for `gpresult` on the client.

```powershell
Import-Module -Name Pester -RequiredVersion 5.7.1
Invoke-Pester -Path .\tests
Invoke-ScriptAnalyzer -Path .\scripts -Recurse -Severity Error,Warning
Invoke-ScriptAnalyzer -Path .\tests -Recurse -Severity Error,Warning
```

GitHub Actions runs the same checks on `windows-latest`.

## Commands I keep next to the tickets

| Command | Use |
| --- | --- |
| `gpresult /r` and `gpresult /h` | Which policies applied, and which were denied |
| `gpupdate /force` | Re-apply policy |
| `rsop.msc` | Same data as gpresult, in a console |
| `ipconfig /all` | Address, DHCP, DNS |
| `nslookup dc01.corp.contoso.local` | DNS |
| `nltest /sc_query:corp.contoso.local` | Secure channel |
| `Test-ComputerSecureChannel -Verbose` | Trust relationship |
| `Get-ADUser sam -Properties LockedOut,Enabled,MemberOf,PasswordLastSet` | Account |
| `Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4740 }` | Lockout caller |
| `Get-ADUserResultantPasswordPolicy` | Which PSO hit an admin account |
| `dsacls <OU>` | Who can reset passwords on that OU |

### Evidence

```text
[output]
```

## Lab log

When something breaks, I add a dated note. I do not invent these.

1. [date] [what broke] [how I fixed it]
2. [date] [what broke] [how I fixed it]
3. [date] [what broke] [how I fixed it]

## Design choices I would keep

Tier 0 stays out of the site OUs so a help-desk delegation cannot reach it. Help desk is an ACL, not Domain Admins. Service accounts are gMSA unless the workload cannot use one. Users go into role groups, and only role groups go onto resource ACLs.

## Snapshots

Name and date of the hypervisor snapshots for `dc01` and the client:

```text
[snapshot]
```
