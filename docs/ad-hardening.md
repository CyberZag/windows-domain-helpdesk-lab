# AD hardening

Lab, not production. Fictional domain `corp.contoso.local`.

This is the security-engineering side of the same lab. The goal is a directory I can explain to a security engineering interview: who is allowed to touch identity, how passwords and tickets are constrained, what I would forward to a SIEM, and how the design pushes back on the three problems I get asked about. Kerberoasting, password spraying, and standing privilege.

An AI coding assistant drafted this note. I did not put exploit steps in it. Detection is event IDs and what they mean. Evidence blocks are for output from this lab, not for a write-up of an attack I ran against someone else.

This lab does not include a SIEM product. The event IDs are the ones I would forward if a collector were added.

## Tiered admin model

Three tiers, matching the OUs in [directory-design.md](directory-design.md).

| Tier | May administer | Must not be used for |
| --- | --- | --- |
| 0 | Domain controllers, the Admin OU, domain Group Policy, the directory itself | Email, the workstation, a file share |
| 1 | Member servers in `OU=Servers` | Domain controllers, daily workstation logon |
| 2 | Workstations and standard user support | Domain controllers, member-server admin rights |

Rules I keep:

- One person, separate accounts. `a.okonkwo` is the daily user. `a.okonkwo.t2` is help desk. I do not put the daily account in `Role-ServiceDesk`.
- Help desk resets passwords through an ACL on the site user OUs. They are not in Domain Admins.
- `scripts/Grant-LabOuDelegation.ps1` refuses `OU=Admin`, `OU=Service`, and `OU=Tier0`.
- Tier 0 sign-in is limited to domain controllers. Workstation and server logon rights for tier 2 do not include the DCs. That is `Lab-Tier0-Logon` in [group-policy.md](group-policy.md).
- Break-glass accounts `bg-01` and a second one exist so I am not locked out of tier 0. They are not used for the day's tickets.

## Protected Users

Tier 0 and tier 1 admin accounts go in the built-in Protected Users group. For those accounts Windows will not accept NTLM, digest, or CredSSP, will not use Kerberos DES or RC4, will not allow delegation, and renews the TGT on a short lifetime (four hours).

I do not put break-glass accounts in Protected Users. They have to sign in when Kerberos is what is broken.

I do not put standard users in Protected Users. A help-desk user who only has NTLM to a lab share would stop being able to work, and that is not the point of the group.

```powershell
Add-ADGroupMember -Identity "Protected Users" -Members a.okonkwo.t0,a.okonkwo.t1
```

Those admin accounts have to exist first. I create them by hand in the tier account OUs. I do not add them with the new-hire CSV.

### Evidence

```text
[output]
```

## Kerberos and NTLM

Lab settings, computer side, in `Lab-Security-Baseline` or a dedicated GPO linked to domain controllers and member computers:

- Network security: configure encryption types allowed for Kerberos. AES128 and AES256. RC4 is off.
- Network security: LAN Manager authentication level. Send NTLMv2 response only. Refuse LM and NTLM. That is level 5.
- Do not store LAN Manager hashes.

gMSA accounts do not have a password I set, so there is no RC4-friendly long-term key I chose. Any `svc-` account that still exists gets AES only and is not in a privileged group.

Turning off NTLM can break an old path. If a lab sign-in fails after the change, I capture the 4776 or 4625 event, name the caller, and decide whether that caller should be Kerberos. I do not turn LM back on to make the error go away.

LLMNR and NetBIOS are off in `Lab-Name-Resolution`. The client uses DNS on `dc01` only.

### Evidence

```text
[output]
```

## LAPS

Windows LAPS, the current one built into Windows Server 2022 and Windows 11, not the old separate installer. Linked to workstation OUs only.

- Enabled
- Password length 14 or more, complexity on
- The local administrator password is unique per PC and rotates
- Help desk reads the LAPS password for a workstation through their tier 2 account, from the workstation OU, when the ticket needs a local admin sign-in
- Domain controllers are not in that OU and do not get this policy

I do not copy a LAPS password into git, a ticket template, or a screenshot that I publish.

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/laps-policy.png`

## Auditing and what I would forward

`Lab-Audit-Policy` turns on advanced audit for logon, account logon, account management, directory service changes, and privilege use. Success and failure where the list below needs both.

| Event | Why it is on the forward list |
| --- | --- |
| 4624 | A logon happened. Type 3 and type 10 are the ones I care about for remote use |
| 4625 | A logon failed. Volume across many accounts is the spray signal |
| 4648 | Explicit credentials. A process used a different account than the one signed in |
| 4672 | Special privileges assigned at logon. Tier 0 noise is expected. The same event on a workstation is not |
| 4720, 4722, 4725, 4726 | User created, enabled, disabled, deleted |
| 4728, 4729 | Member added to or removed from a global security group |
| 4732, 4733 | Member added to or removed from a domain local security group |
| 4756, 4757 | Member added to or removed from a universal security group |
| 4738 | A user account was changed |
| 4740 | Account locked out. Includes the caller computer |
| 4768 | Kerberos TGT requested |
| 4769 | Kerberos service ticket requested. Encryption type is the field I keep |
| 4771 | Kerberos pre-authentication failed |
| 4776 | NTLM authentication. I want this rare after the NTLM policy above |
| 5136 | A directory object was changed |
| 4662 | Directory object access, once object auditing is on for the Admin OU |

I would forward those to a SIEM with the domain controller as the source. I do not claim a collector is running in this lab until the evidence block says so.

### Evidence

```text
[output]
```

## What this design pushes back on

### Kerberoasting

A Kerberoast is an offline guess against a service account password. Anyone who can authenticate asks for a service ticket and takes the ciphertext home. The impact is that service account's rights, which is a serious problem if the account was also a domain admin.

How this lab avoids the easy version:

- Services use a gMSA, which does not have a password I can dump and crack.
- A leftover `svc-` account is AES only, is not in a privileged group, and is not used for interactive logon.
- RC4 is disabled, so a 4769 with encryption type 0x17 (RC4-HMAC) is not normal here.

How I would notice:

- 4769 for a service account, especially with encryption type 0x17
- 4769 volume for one account from a workstation that should not be requesting it

### Password spraying

A spray tries one or a few passwords against many accounts so the lockout counter moves slowly. The impact is a standard user session, then whatever that user can read.

How this lab makes it noisy:

- Lockout at 5 bad passwords, 15 minute window, on the domain policy
- Admin accounts are on `PSO-Admins` and are not the names people type at the desk
- The daily account and the admin account do not share a password. I do not store either one in the repo

How I would notice:

- Many 4625 events, many account names, one source, a short period
- 4771 alongside those failures
- 4740 if the spray crossed the lockout threshold
- A single 4624 after that pattern

I still read 4740 for the caller computer before I unlock. Unlocking in a loop hides the spray.

### Excessive privilege

The impact of a help-desk account in Domain Admins, or a service account in Domain Admins, is the directory itself after one workstation is lost.

How this lab limits it:

- Help desk is an ACL for reset, `pwdLastSet`, and `lockoutTime` on site user OUs. Not full control. Not the Admin OU.
- Role groups and resource groups are separated. A new hire script cannot drop someone into a resource group and also into Domain Admins. It only adds the department role group.
- Tier 0 accounts are the only ones that should show 4672 on a domain controller as a matter of course
- Protected Users and the logon restrictions keep tier 2 sessions off the DCs

How I would notice:

- 4728, 4732, or 4756 adding an unexpected member to Domain Admins, Enterprise Admins, Schema Admins, Account Operators, or `Role-Tier0-Admins`
- 4672 on a workstation for an account that should not have it
- 4738 or 5136 changing the Admin OU or a GPO link

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/audit-policy.png`
