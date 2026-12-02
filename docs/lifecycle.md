# User lifecycle

Lab, not production. Fictional domain `corp.contoso.local`. Fictional users only.

This is the joiner, mover, and leaver path I use in the lab, plus the password and lockout work a help desk does on the same accounts. No password is written in this file. Evidence blocks are for output I capture myself.

An AI coding assistant drafted the procedures. The scripts are the ones in `scripts/`.

## Joiner

1. Ticket has the person's name, department, site, and manager. The person in the lab is fictional, from `samples/new-hires.csv` or a row I add in the same shape.
2. Confirm the department OU exists, for example `OU=Helpdesk,OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local`.
3. Run `scripts/New-LabUser.ps1` with `-WhatIf`, then for real. The script creates an enabled user, adds `Role-Helpdesk` (or the role group for that department), and requires a password change at next logon. I type the temporary password when asked. It is not stored in the script or the report.
4. Home drive: create `\\dc01\Home\<sam>` and grant that user Modify on their folder only. Then:

```powershell
.\scripts\Set-LabUserHome.ps1 -Identity a.okonkwo -HomeRoot "\\dc01\Home" -RequestNote "Ticket 03" -WhatIf
```

5. Mailbox: this lab has no mail server. The joiner ticket gets a line "Mailbox requested" and I stop there. I do not create a fake mailbox or a fake Exchange result.
6. The person signs in and is forced to change the password. I check the account, not the password:

```powershell
Get-ADUser -Identity a.okonkwo -Properties Department, MemberOf, HomeDirectory, HomeDrive, PasswordLastSet, Enabled
```

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/07-new-user.png`

## Mover

A move is a department or site change. The account stays enabled.

```powershell
.\scripts\Move-LabUser.ps1 -Identity b.singh -TargetOU "OU=Helpdesk,OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" -AddGroup Role-Helpdesk -RemoveGroup Role-Finance -RequestNote "Ticket 13" -WhatIf
```

I do not remove `Domain Users`. The script refuses that. Resource groups follow the role group, so I change role groups and let AGDLP do the rest. If the home folder path is site-specific, I update it with `Set-LabUserHome.ps1` after the move.

### Evidence

```text
[output]
```

## Leaver

Disable, remove extra groups, move to the site Disabled OU, keep the account for the retention window I wrote on the ticket. I do not delete the account in this lab.

TOR disabled OU: `OU=Users,OU=Disabled,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local`

```powershell
.\scripts\Disable-LabLeaver.ps1 -Identity c.nguyen -DisabledOU "OU=Users,OU=Disabled,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" -RequestNote "Ticket 04" -WhatIf
```

The script leaves `Domain Users` in place because it is the primary group. A second run records what is already done and does not error on it. Home folder access is removed by disabling the account and taking the user off the role group. I record the folder path on the ticket so it can be kept or removed later. I do not put a password on that ticket.

### Evidence

```text
[output]
```

## Password change and reset

A change is the user at the workstation: Ctrl+Alt+Delete, change password. I do not need a script for that.

A reset is help desk, after the identity check printed by the script (employee number, callback to the number on file, or a written manager approval).

```powershell
.\scripts\Reset-LabUserPassword.ps1 -Identity a.okonkwo -RequestNote "Ticket 01" -WhatIf
.\scripts\Reset-LabUserPassword.ps1 -Identity a.okonkwo -RequestNote "Ticket 01"
```

The script sets "user must change password at next logon" (`pwdLastSet` to 0 through `Set-ADUser -ChangePasswordAtLogon $true`). It refuses a disabled account. It does not unlock. If the account is also locked, that is a second action after a second look at the caller.

Help desk can do this only on the user OUs delegated to `Role-ServiceDesk`, and only with their `.t2` account.

### Evidence

```text
[output]
```

## Unlock

```powershell
.\scripts\Get-LabLockedOutUser.ps1 -SearchBase "OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local"
.\scripts\Unlock-LabUser.ps1 -Identity b.singh -RequestNote "Ticket 02" -WhatIf
```

If `LockedOut` is false, the unlock script changes nothing.

## Where the lockout came from (event 4740)

4740 is written on the domain controller that processed the bad password. It names the account and the caller computer.

On `dc01`:

```powershell
Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4740 } -MaxEvents 20
```

I read `TargetUserName` and `TargetDomainName` and the caller machine in the message. Then I check that machine for a stale credential (scheduled task, mapped drive, phone, service). I do not unlock in a loop without finding the caller. A spray against many accounts shows up as many 4625 events and several 4740 events close together. That is in [ad-hardening.md](ad-hardening.md).

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/event-4740.png`

## Reports I run on a schedule in the lab

These only read.

```powershell
.\scripts\Get-LabStaleAccount.ps1 -Days 90 -SearchBase "OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local"
.\scripts\Get-LabPasswordExpiry.ps1 -WithinDays 14 -SearchBase "OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local"
.\scripts\Get-LabGroupMember.ps1 -Group Role-Helpdesk
```

A stale row or an expiring password becomes a ticket. The script does not disable anyone by itself.

### Evidence

```text
[output]
```
