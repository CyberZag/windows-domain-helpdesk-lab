# Lab platform

Lab, not production. Fictional domain `corp.contoso.local`. Fictional users only. No passwords, home addresses, or real tenant names in this repo.

This is how the two virtual machines are built. The directory, Group Policy, lifecycle, and hardening are in the other docs. Evidence blocks are for screenshots and command output I capture myself, with the date visible. Files go under [docs/screenshots/](screenshots/README.md).

## What the platform is

Two virtual machines on an isolated virtual network:

```text
+-------------------+          isolated switch          +----------------------+
| Windows 11 client |-----------------------------------| Windows Server 2022  |
| joined to domain  |   no route to the home LAN        | dc01                 |
| gets DHCP         |                                   | AD DS, DNS, DHCP     |
+-------------------+                                   | forest               |
                                                        | corp.contoso.local   |
                                                        +----------------------+
```

`dc01` is the domain controller. The client is the workstation I use for sign-in, the mapped drive, and Group Policy.

## Rules for this lab

- Keep both virtual machines on a host-only or internal switch. Do not bridge them onto your home Wi-Fi.
- The domain name is `corp.contoso.local`. The NetBIOS name is `CORP`.
- Pick the lab administrator password at install time and store it in a password manager. Do not put it in this repo, in a ticket, or in a screenshot.
- The help-desk scripts ask for a temporary user password at runtime. They are written so that password is not saved in the script or the report. Read the report before you copy any of it into a ticket.
- On a real service desk this work would be done with a delegated help-desk account, not Domain Admin. Domain Admin is acceptable on this isolated lab. Say that out loud if you walk someone through it.

## Tools to download

Download these on the host computer before you disconnect the lab from the internet. Versions below are the ones to install. Write the exact version you actually installed in the README after you install it. Do not fill that in early.

- VirtualBox, or Hyper-V if your Windows edition includes it
- Windows Server 2022 evaluation ISO from the Microsoft Evaluation Center (180-day evaluation)
- Windows 11 Enterprise evaluation ISO from the same place
- This git repo, copied onto the server later (a shared folder, an ISO, or a copy before you remove the external network)

Optional, and not required: osTicket or GLPI. The markdown tickets in [docs/tickets/](tickets/README.md) are the ticket queue for this lab.

## Example addresses

Use this plan on the isolated virtual switch. These addresses match VLAN 20 in the warehouse network lab. They are not a home LAN.

| Item | Value |
| --- | --- |
| Network | 10.20.20.0/24 |
| Mask | 255.255.255.0 |
| Domain controller name | dc01 |
| Domain controller address | 10.20.20.10 |
| DHCP scope | 10.20.20.100 through 10.20.20.200 |
| DHCP exclusion | 10.20.20.10 (the domain controller is static, so the scope must not hand that address out) |
| DNS handed to clients | 10.20.20.10 |
| Default gateway | none on the isolated lab switch. In the warehouse network lab, clients reach this VLAN through DHCP relay. |

In the warehouse network lab, dc01 sits on VLAN 20 (10.20.20.10) and clients receive addresses through DHCP relay; see https://github.com/CyberZag/warehouse-network-lab.

A reservation is a DHCP lease pinned to a MAC address. The domain controller should not be a DHCP client. Give it the static address, and exclude that address from the scope. The project notes call that the reservation for the server. The client should get a normal dynamic lease. You can add a real reservation for the client's MAC later if you want it to keep one address. Do not also set that same address as a static address on the client.

## 1. Create the virtual machines

Server:

- Name: dc01
- RAM: 2 GB
- Disk: 40 GB
- Network: the isolated switch only
- Install Windows Server 2022 evaluation with the desktop experience
- Hostname: `dc01`

Client:

- Name: client01
- RAM: 4 GB
- Disk: 64 GB
- Windows 11 evaluation needs more RAM than the server spec above, or the install is painful
- Network: the same isolated switch
- Install Windows 11 Enterprise evaluation

Edition and build from System settings:

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/01-server-system.png`

## 2. Give the server a static address

On dc01, set:

- Address 10.20.20.10
- Mask 255.255.255.0
- No default gateway
- Preferred DNS 127.0.0.1 for the promotion

After the domain is promoted, set preferred DNS to 10.20.20.10 and alternate DNS to 127.0.0.1.

### Evidence

```text
[output]
```

## 3. Install AD DS and DNS, and promote a new forest

In Server Manager, add the Active Directory Domain Services role and accept the DNS and management tools it offers. Promote this server to a new forest:

- Root domain name: `corp.contoso.local`
- Forest and domain functional level: the highest the wizard offers for this evaluation
- DNS server: yes
- NetBIOS domain name: `CORP`
- Directory Services Restore Mode password: choose one and store it outside the repo

Restart when the wizard says to.

After the restart, sign in as `CORP\Administrator`.

Checks to run yourself. Save the output in your own notes:

```text
ipconfig /all
dcdiag
Get-ADDomain
```

`dcdiag` will print a list of tests. Some warnings are normal on a brand-new single domain controller. Read them. If something fails, that failure belongs in "What broke and how I fixed it" in the README, with the date. Do not type a passing summary here in advance.

### Evidence

```text
[output]
```

Screenshots: `docs/screenshots/02-server-manager-adds.png`, `docs/screenshots/03-dcdiag.png`

The Active Directory PowerShell module is installed with the role. If a script says the module is missing, run:

```powershell
Import-Module ActiveDirectory
```

## 4. DHCP

Install the DHCP Server role. Authorize it in the domain when the warning appears.

Create a scope:

- Name: Lab clients
- Start: 10.20.20.100
- End: 10.20.20.200
- Mask: 255.255.255.0
- Exclusion: 10.20.20.10
- Router option: leave empty
- DNS option: 10.20.20.10
- DNS domain name: corp.contoso.local

Activate the scope. Restart the DHCP service if the scope does not look active.

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/04-dhcp-scope.png`

The client lease is recorded in the evidence block on the join step.

## 5. Join the Windows 11 client

On the client, set the adapter to obtain an address and DNS automatically. Run `ipconfig /all`. The lease comes from 10.20.20.100-200, the DHCP server is 10.20.20.10, and DNS is 10.20.20.10.

### Evidence

```text
[output]
```

If the client does not get an address, stop and use ticket 07 after you have looked. Do not skip ahead by typing a static address that matches the server.

Join the domain:

- Settings, System, About, Domain or workgroup, Change
- Domain: `corp.contoso.local`
- Use `CORP\Administrator` for the join
- Restart

Screenshots: `docs/screenshots/05-client-ipconfig.png`, `docs/screenshots/06-client-domain-join.png`

Sign in once as `CORP\Administrator` to confirm the join. Standard users come from the new-hire script after the directory exists.

## 6. Directory, policy, and the rest of the lab

The OU tree, AGDLP groups, account names, and help-desk delegation are in [directory-design.md](directory-design.md). I build them with:

```powershell
.\scripts\New-LabDirectory.ps1 -OuCsvPath .\samples\ous.csv -GroupCsvPath .\samples\groups.csv -WhatIf
.\scripts\New-LabDirectory.ps1 -OuCsvPath .\samples\ous.csv -GroupCsvPath .\samples\groups.csv
```

New computers join into the workstation OU for the site:

```text
redircmp "OU=Workstations,OU=Computers,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local"
```

Move the client that joined before `redircmp` ran:

```powershell
Get-ADComputer -Identity client01 | Move-ADObject -TargetPath "OU=Workstations,OU=Computers,OU=TOR,OU=Sites,OU=Corp,DC=corp,DC=contoso,DC=local" -Confirm:$false
```

Use the computer name from the join if it is not `client01`. The naming standard for a new workstation is `TOR-WS001`.

New hires, the home drive, movers, leavers, resets, and unlocks are in [lifecycle.md](lifecycle.md). Group Policy, LAPS, and the admin password PSO are in [group-policy.md](group-policy.md). Hardening is in [ad-hardening.md](ad-hardening.md).

The company share is `C:\Shares\Company`, shared as `Company` (`\\dc01\Company`). NTFS follows the resource groups, not individual users.

| Resource group | Share | NTFS |
| --- | --- | --- |
| Domain Admins | Full | Full control |
| `Res-Share-Company-Modify` | Change | Modify |
| `Res-Share-Company-Read` | Change | Read and execute |
| SYSTEM | not on the share | Full control |

`Role-Helpdesk` is a member of the Modify group. `Role-Finance` and `Role-Staff` are members of the Read group. Effective Access for one user from each side is ticket 05.

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/08-effective-access.png`

On the client, after policy:

```text
gpupdate /force
gpresult /r
```

### Evidence

```text
[output]
```

Screenshot: `docs/screenshots/09-gpresult.png`

Tickets are in [docs/tickets/](tickets/README.md). DHCP, DNS, and duplicate-address faults get put back before I leave the lab: client on DHCP, DNS pointed at `dc01`.

## Snapshots

Hypervisor snapshot name and date for `dc01` and the client:

```text
[snapshot]
```

## Scripts on the server

Pester does not need a domain. The scripts do. I copy this repo to `dc01` and run them there. `reports/` is gitignored. I read a report before I paste it into a ticket, and I confirm the temporary password is not in it.

## Screenshot files

| File | What it is |
| --- | --- |
| `docs/screenshots/01-server-system.png` | Server edition and build |
| `docs/screenshots/02-server-manager-adds.png` | AD DS installed |
| `docs/screenshots/03-dcdiag.png` | `dcdiag` summary |
| `docs/screenshots/04-dhcp-scope.png` | DHCP scope |
| `docs/screenshots/05-client-ipconfig.png` | Client `ipconfig /all` |
| `docs/screenshots/06-client-domain-join.png` | Client domain |
| `docs/screenshots/07-new-user.png` | A new user and their role group |
| `docs/screenshots/08-effective-access.png` | Share Effective Access |
| `docs/screenshots/09-gpresult.png` | `gpresult` |
| `docs/screenshots/delegation-users-ou.png` | Help-desk ACL |
| `docs/screenshots/event-4740.png` | Lockout event |
| `docs/screenshots/laps-policy.png` | LAPS GPO |
| `docs/screenshots/audit-policy.png` | Audit policy |

### Evidence

```text
[output]
```
