Lab, not production. Fictional domain and users.

Status: in progress. Scripts and tests are written; lab results and screenshots will be added after I run them in my home lab.

I am Zagros Saeedi. This repo is a home lab for help-desk practice while I look for a junior IT support role in Toronto. I have not built the virtual machines yet. I have not run these scripts on a domain. I have not used them at a job or on a production network.

Cursor, an AI coding assistant, drafted the scripts, the tests, the workflow, and these docs. I will build the VMs, run the scripts, take the screenshots, and fill in the tickets myself. If someone asks me to walk through this, I will only talk about the steps I have actually done.

Do not add a resume line for this project until the lab has been built and I can explain every step. That line is not in this file on purpose.

## What this lab is

A small Windows domain I can break and fix at home:

- One Windows Server evaluation virtual machine as a domain controller (`dc01`)
- One Windows 11 evaluation virtual machine joined to the domain
- An isolated virtual switch, not my home Wi-Fi
- A fictional forest, `corp.contoso.local`
- Help-desk scripts for new hires, password resets, unlocks, and leavers
- Ten ticket templates I will fill in after I do the work

The build steps are in [docs/lab-setup.md](docs/lab-setup.md). The tickets are in [docs/tickets/](docs/tickets/README.md). Screenshots will go in [docs/screenshots/](docs/screenshots/README.md). That folder is empty.

```text
+-------------------+          isolated switch          +----------------------+
| Windows 11 client |-----------------------------------| Windows Server 2022  |
| joined to domain  |   no route to the home LAN        | dc01                 |
| gets a DHCP lease |                                   | AD DS, DNS, DHCP     |
+-------------------+                                   | corp.contoso.local   |
                                                        +----------------------+
```

## Skills this is meant to show

These are help-desk tasks, once I have done them in the lab:

- Create a user from a spreadsheet and put them in the right groups
- Reset a password and make the person change it at next logon
- Unlock an account after checking that the caller is who they say they are
- Disable a leaver, take them out of their groups, and move them to a Disabled OU
- List who is locked out
- Map a drive and set a password policy with Group Policy
- Share a folder and decide who can change files
- Write a ticket that says what I checked and how I checked the fix

## Tools

I have not installed these yet. This is the plan, from [docs/lab-setup.md](docs/lab-setup.md):

- VirtualBox or Hyper-V
- Windows Server 2022 evaluation
- Windows 11 Enterprise evaluation
- PowerShell with the ActiveDirectory module, which the AD DS install adds on the domain controller

I will write the versions I actually installed after the build. I will not guess them.

## How the onboarding script decides groups

| Department in the CSV | Groups |
| --- | --- |
| Helpdesk | Helpdesk and Everyone-Share |
| Finance | Finance and Everyone-Share |
| Staff | Everyone-Share |

The starter roster is [samples/new-hires.csv](samples/new-hires.csv). Ten fictional people. There is no password column. The script refuses a password column so a password is not stored in git.

## How to run the scripts

Run these on the lab domain controller, from the repo folder, after Active Directory is installed. They do nothing useful on a PC that is not in the lab domain.

If Windows blocks the scripts, allow them for this window only:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
Import-Module ActiveDirectory
```

Help for any script:

```powershell
Get-Help .\scripts\New-LabUser.ps1 -Full
```

Run `-WhatIf` before a real change. Reset, unlock, and leaver also ask you to confirm, because those are easy to do to the wrong person. Each of those three prints an identity reminder first. Confirm the caller, or the leaver request, before you answer yes. Do not write the password in the ticket.

Reports land in `reports/`. That folder is gitignored. The scripts are written so the temporary password is not put in the report. I will still read the file before I copy anything into a ticket.

### New hire

```powershell
.\scripts\New-LabUser.ps1 -CsvPath .\samples\new-hires.csv -TargetOU "OU=Staff,DC=corp,DC=contoso,DC=local" -WhatIf
.\scripts\New-LabUser.ps1 -CsvPath .\samples\new-hires.csv -TargetOU "OU=Staff,DC=corp,DC=contoso,DC=local"
```

What it does, in order:

1. Reads the CSV and rejects a bad row before it talks to Active Directory. If any row is bad, it creates nobody.
2. Refuses a password column. I type the temporary password when it asks, or I pass a SecureString. It is not in the script.
3. Skips a person who already has an account, so I can run it twice.
4. Creates an enabled user in the OU I name, adds the department groups, and requires a password change at next logon.
5. Writes a CSV report and a text log.

The same temporary password is used for every new account in that run. Each person has to change it at the next logon.

### Password reset

```powershell
.\scripts\Reset-LabUserPassword.ps1 -Identity a.okonkwo -RequestNote "Ticket 01 practice" -WhatIf
.\scripts\Reset-LabUserPassword.ps1 -Identity a.okonkwo -RequestNote "Ticket 01 practice"
```

It will not reset a disabled account. It does not unlock the account. `-RequestNote` is a one-line reason, usually the ticket number. It is written to the report, so it must not be a password.

### Unlock

```powershell
.\scripts\Unlock-LabUser.ps1 -Identity b.singh -RequestNote "Ticket 02 practice" -WhatIf
.\scripts\Unlock-LabUser.ps1 -Identity b.singh -RequestNote "Ticket 02 practice"
```

If the account is not locked, it makes no change. If the account is disabled, it refuses.

### Leaver

```powershell
.\scripts\Disable-LabLeaver.ps1 -Identity c.nguyen -DisabledOU "OU=Disabled,DC=corp,DC=contoso,DC=local" -RequestNote "Ticket 04 practice" -WhatIf
.\scripts\Disable-LabLeaver.ps1 -Identity c.nguyen -DisabledOU "OU=Disabled,DC=corp,DC=contoso,DC=local" -RequestNote "Ticket 04 practice"
```

It disables the account, removes every group except Domain Users, and moves the account to the Disabled OU. Domain Users is the primary group, so it stays. Running it again is safe: steps that are already done are skipped and written to the report. It does not delete the account.

### Who is locked out

```powershell
.\scripts\Get-LabLockedOutUser.ps1
.\scripts\Get-LabLockedOutUser.ps1 -SearchBase "OU=Staff,DC=corp,DC=contoso,DC=local"
```

This one only reads. It does not unlock anyone.

## Tests

The tests mock the Active Directory commands, so they run on a PC that is not in a domain. They do not prove the lab works. They prove the scripts reject bad input, honour `-WhatIf`, skip people who already exist, and do not write the temporary password into the report.

```powershell
Install-Module -Name Pester -RequiredVersion 5.7.1 -Scope CurrentUser -Force -SkipPublisherCheck
Install-Module -Name PSScriptAnalyzer -RequiredVersion 1.25.0 -Scope CurrentUser -Force
Import-Module -Name Pester -RequiredVersion 5.7.1
Invoke-Pester -Path .\tests
Invoke-ScriptAnalyzer -Path .\scripts -Recurse -Severity Error,Warning
Invoke-ScriptAnalyzer -Path .\tests -Recurse -Severity Error,Warning
```

GitHub Actions runs the same checks on `windows-latest`. See [.github/workflows/analyze-and-test.yml](.github/workflows/analyze-and-test.yml).

## Commands I will keep next to me

No sample output. I will run these and keep what they print.

| Command | What I use it for |
| --- | --- |
| `gpresult /r` | Which policies applied to this user and this computer |
| `gpupdate /force` | Re-apply policy now |
| `ipconfig /all` | Address, DHCP server, DNS servers |
| `ipconfig /release` and `ipconfig /renew` | Drop and request a DHCP lease |
| `nslookup dc01.corp.contoso.local` | Does DNS answer |
| `net user a.okonkwo /domain` | Account check from a client |
| `Get-ADUser a.okonkwo -Properties LockedOut,Enabled,MemberOf` | Account check from the server |
| `Search-ADAccount -LockedOut -UsersOnly` | Who is locked |
| `dcdiag` | Domain controller health |
| `Get-ADDomain` | Domain name and mode |

## What broke and how I fixed it

I have not run the lab yet, so there is nothing here. The point of this section is three real breaks from my own run. I will not invent them.

1. [fill in after it breaks] Date, what broke, how I fixed it.
2. [fill in after it breaks] Date, what broke, how I fixed it.
3. [fill in after it breaks] Date, what broke, how I fixed it.

## What I would do differently

Not yet. I will write this after the first full run of the lab.

## Snapshots

Not taken. After the lab works I will snapshot both virtual machines and write the snapshot name and the date here.

## Done when

- [ ] Both virtual machines built on an isolated network
- [ ] Domain corp.contoso.local promoted, with DNS and DHCP
- [ ] Client joined
- [ ] OUs, groups, the share, and the Group Policies created
- [ ] Scripts run with -WhatIf, then for real, on the lab domain
- [ ] Ten tickets filled in with what I actually saw
- [ ] Screenshots saved with the date visible
- [ ] Three real "what broke" notes written above
- [ ] Snapshots taken and named above
