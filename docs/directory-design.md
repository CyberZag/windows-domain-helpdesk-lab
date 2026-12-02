# Directory design: corp.contoso.local

Lab, not production. Fictional company, fictional domain, fictional users.

Contoso in this lab is a single-forest, single-domain company with two sites in the directory: TOR (Toronto distribution warehouse and office) and OTT (Ottawa branch). The machines in the lab are the domain controller `dc01` and one Windows 11 client on the TOR site. OTT exists in the directory so a second site has a place to land. It does not imply a second server is running.

In production I would use a subdomain of a registered domain (for example ad.contoso.com); .local is kept here because the lab is isolated.

NetBIOS name: `CORP`. DNS name: `corp.contoso.local`.

## Diagram

```text
corp.contoso.local
└── OU=Corp
    ├── OU=Admin
    │   ├── OU=Tier0
    │   │   ├── OU=Accounts
    │   │   └── OU=Groups
    │   ├── OU=Tier1
    │   │   ├── OU=Accounts
    │   │   └── OU=Groups
    │   └── OU=Tier2
    │       ├── OU=Accounts
    │       └── OU=Groups
    ├── OU=Service
    │   ├── OU=gMSA
    │   └── OU=Users
    ├── OU=Groups
    │   ├── OU=Roles          global role groups
    │   └── OU=Resources      domain local resource groups
    └── OU=Sites
        ├── OU=TOR
        │   ├── OU=Users
        │   │   ├── OU=Helpdesk
        │   │   ├── OU=Finance
        │   │   └── OU=Staff
        │   ├── OU=Computers
        │   │   └── OU=Workstations
        │   ├── OU=Servers
        │   └── OU=Disabled
        │       ├── OU=Users
        │       └── OU=Computers
        └── OU=OTT
            └── (same shape as TOR)
```

Domain controllers stay in the built-in `Domain Controllers` container. I do not move `dc01` under a site OU. A help-desk ACL on a site OU must never be able to reset a domain controller or a tier 0 account.

Admin accounts and service accounts are not under the site. They are domain-wide on purpose. Site OUs hold standard users, their workstations, member servers for that site, and disabled objects from that site.

`samples/ous.csv` is this tree in parent-before-child order. `scripts/New-LabDirectory.ps1` creates it.

## Naming

| Object | Pattern | Example |
| --- | --- | --- |
| Standard user | `i.surname`, lower case, 20 characters or fewer | `a.okonkwo` |
| Tier 0 admin | same person, suffix `.t0`. Not the daily account | `a.okonkwo.t0` |
| Tier 1 admin | suffix `.t1` | `a.okonkwo.t1` |
| Tier 2 admin | suffix `.t2`. Help desk uses this one | `a.okonkwo.t2` |
| Break-glass | `bg-` plus a number. Two accounts. Not a person's daily name | `bg-01` |
| Workstation | `SITE-WS` plus three digits. 15 characters or fewer | `TOR-WS001` |
| Member server | `SITE-SV` plus three digits | `TOR-SV001` |
| First domain controller | `dc01` in this lab | `dc01` |
| gMSA | `gmsa-` plus a short job. No password I type | `gmsa-backup` |
| Service user, only when gMSA will not work | `svc-` plus a short job. Interactive logon denied | `svc-legacyapp` |
| Role group (global) | `Role-` plus the job | `Role-Helpdesk` |
| Resource group (domain local) | `Res-` plus the resource and the right | `Res-Share-Company-Modify` |

UPN suffix is `@corp.contoso.local`. The UPN matches the SamAccountName: `a.okonkwo@corp.contoso.local`.

Display name is the given name and surname: `Amira Okonkwo`.

## Account types

Standard users live in the department OU for their site. They sign in to a workstation. They are not local administrators. They are not in Domain Admins, Account Operators, or Server Operators.

Admin accounts are a second account for the same person. The daily account never gets an admin right. Tier 0 can manage identity (domain controllers, the Admin OU, Group Policy for the domain). Tier 1 can manage member servers. Tier 2 can support workstations and standard users. A tier 2 account is not a member of a tier 0 group.

Help desk is `Role-ServiceDesk`. Members are tier 2 admin accounts, not the standard `a.okonkwo` login. Delegation, not group membership in Domain Admins, is how they reset passwords. See [ad-hardening.md](ad-hardening.md) and the delegation section below.

Service accounts prefer a gMSA. `scripts/New-LabGmsa.ps1` creates one. The KDS root key in that script uses an effective time 10 hours in the past so this lab forest can use the key in the same session. I do not do that in a forest I do not own. A `svc-` user account is only for a task that cannot use a gMSA. That account cannot log on interactively, is not in a privileged group, and its password is not stored in this repo.

Break-glass accounts are for the day tier 0 sign-in is broken. They are members of Domain Admins. They are not in Protected Users, because they have to work when Kerberos is in a bad state. Their passwords are not in git.

## Groups (AGDLP)

Accounts go into global role groups. Role groups go into domain local resource groups. Resource groups are what appear on the share, the printer, and the app. I do not put a user directly on an NTFS ACL.

| Account | Global role | Domain local resource | Right |
| --- | --- | --- | --- |
| `a.okonkwo` and other Helpdesk users | `Role-Helpdesk` | `Res-Share-Company-Modify` | Modify on `\\dc01\Company` |
| `a.okonkwo` | `Role-Helpdesk` | `Res-Print-LabPrinter-Print` | Print on `\\dc01\LabPrinter` |
| `b.singh` and other Finance users | `Role-Finance` | `Res-Share-Company-Read` | Read on `\\dc01\Company` |
| `b.singh` | `Role-Finance` | `Res-App-Finance-User` | Use of the lab Finance app placeholder |
| Staff users | `Role-Staff` | `Res-Share-Company-Read` | Read on `\\dc01\Company` |
| `a.okonkwo.t2` | `Role-ServiceDesk` | (no share right from this group) | ACL on the site user OUs only |

`Role-ServiceDesk` is also a member of `Role-Tier2-Admins`, so the admin password policy and the tier 2 GPOs apply to help-desk operators. That nesting is in `samples/groups.csv`. `scripts/New-LabUser.ps1` adds a new hire only to the role group for their department. It does not add them to a resource group.

This forest is one domain, so I do not need universal groups. If a second domain ever existed, the role groups that must be seen in both domains would become universal. That is not this lab.

## Delegation of control

Help desk can reset passwords, force a change at next logon, and unlock accounts for standard users in a site. They cannot do that to tier 0, tier 1, service accounts, or gMSAs.

Scope for TOR:

`OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local`

The same delegation is applied to `OU=Users,OU=OTT,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local` when that site is in use. It is not applied to `OU=Admin` or `OU=Service`. `scripts/Grant-LabOuDelegation.ps1` refuses those OUs.

Wizard path, for the record I keep next to the script: Active Directory Users and Computers, right-click the Users OU, Delegate Control, add `CORP\Role-ServiceDesk`, create a custom task, only user objects, and grant:

- Reset password
- Read and write `pwdLastSet`
- Read and write `lockoutTime`

The script does the same three rights with `dsacls`. Run `-WhatIf` first.

```powershell
.\scripts\Grant-LabOuDelegation.ps1 -OuDn "OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" -Group Role-ServiceDesk -WhatIf
.\scripts\Grant-LabOuDelegation.ps1 -OuDn "OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" -Group Role-ServiceDesk
```

The three lines the script runs:

```text
dsacls "OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" /I:S /G "CORP\Role-ServiceDesk:CA;Reset Password;user"
dsacls "OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" /I:S /G "CORP\Role-ServiceDesk:WP;pwdLastSet;user"
dsacls "OU=Users,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" /I:S /G "CORP\Role-ServiceDesk:WP;lockoutTime;user"
```

`/I:S` inherits to user objects in child department OUs (Helpdesk, Finance, Staff). It does not grant full control, delete, or the right to change group membership.

Check the ACL after a real run. Paste `dsacls` output in the evidence block. Do not type a password into that output.

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/delegation-users-ou.png`

## Where the build commands live

| Step | Command or file |
| --- | --- |
| Create OUs and groups | `.\scripts\New-LabDirectory.ps1 -OuCsvPath .\samples\ous.csv -GroupCsvPath .\samples\groups.csv` |
| New hire into a department OU | `.\scripts\New-LabUser.ps1` with `-TargetOU` set to that department |
| Home folder attribute | `.\scripts\Set-LabUserHome.ps1` |
| gMSA | `.\scripts\New-LabGmsa.ps1` |
| Help-desk rights | `.\scripts\Grant-LabOuDelegation.ps1` |

Run `-WhatIf` before the real change. Reports go to `reports/`, which is gitignored.

### Evidence

```text
[output]
```
