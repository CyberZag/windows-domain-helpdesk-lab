# Help-desk directory tasks

Lab, not production. Fictional domain `corp.contoso.local`.

These are the faults I work in this lab. Each one has the checks I run and a place to paste what I actually saw. I do not fill the evidence block with a result I did not capture.

## Cannot log on

Ask what the screen says before changing anything. The usual split:

| What they report | First checks |
| --- | --- |
| Unknown user name or bad password | `Get-ADUser` for the SamAccountName. Confirm they are using `CORP\a.okonkwo`, not the local PC account |
| Account locked | `Get-LabLockedOutUser.ps1`, then event 4740, then `Unlock-LabUser.ps1` after the identity check |
| Must change password, or password expired | `Get-LabPasswordExpiry.ps1` and `PasswordLastSet`. A reset with change-at-next-logon if they cannot get in |
| Account disabled | Leaver OU and `Enabled`. Do not re-enable a leaver without the ticket that says so |
| No logon servers | Client DNS and the secure channel. That is the trust section below |

Commands on `dc01`:

```powershell
Get-ADUser -Identity a.okonkwo -Properties Enabled, LockedOut, PasswordExpired, PasswordLastSet, AccountExpirationDate
.\scripts\Get-LabLockedOutUser.ps1
```

On the client:

```text
nltest /sc_query:corp.contoso.local
```

### Evidence

```text
[output]
```

## Trust relationship failed

The computer password and the domain disagree. I see "the trust relationship between this workstation and the primary domain failed".

Checks:

```text
nltest /sc_query:corp.contoso.local
Test-ComputerSecureChannel -Verbose
```

Fix I use, from an elevated prompt on the client, with a domain account that can join computers:

```powershell
Test-ComputerSecureChannel -Repair -Credential (Get-Credential)
```

`Get-Credential` prompts. I do not put that password in the ticket. If repair fails, I reset the computer account in Active Directory and rejoin. I record which one I did.

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/trust-relationship.png`

## Group Policy is not applying

```text
gpupdate /force
gpresult /r
gpresult /h C:\Lab\gpresult.html
```

I read the Denied section. Typical causes in this lab:

- The GPO is not linked to the OU the user or computer is actually in (`Get-ADUser` distinguished name)
- Security filtering removed Authenticated Users and did not add the role group, or removed Read
- The computer has not restarted since a computer-side setting changed
- DNS is wrong, so the client is not talking to `dc01`

I compare the OU in the directory with the link in [group-policy.md](group-policy.md). Ticket 06 is the filtering case: deny Apply for one user, capture `gpresult /r`, remove the deny, capture it again.

### Evidence

```text
[output]
```

## Mapped drive is missing

```text
gpresult /r
net use
```

Checks, in order: the user is in a department OU under TOR (the drive map GPO is linked there), the preference applied, `\\dc01\Company` opens in Explorer, and the user is in `Role-Helpdesk`, `Role-Finance`, or `Role-Staff` as designed. A missing drive with a working UNC path is policy. A failing UNC path is the share or DNS, which is ticket 05 or ticket 08.

### Evidence

```text
[output]
```

## Printer is missing

```text
gpresult /r
Get-Printer
```

The lab printer is `\\dc01\LabPrinter`, deployed by `Lab-Printer-TOR`. If the GPO applied and the share is absent, the printer share was not created. If the share exists and the GPO is denied, it is filtering. I write which of those I found. I do not write that the printer appeared if I did not see it.

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/printer-missing.png`
