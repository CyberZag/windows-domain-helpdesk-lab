# Build the lab

This is the procedure. It is not a record of a build that has already been done. Nothing below has been run on a virtual machine yet. When a step says to write down what you saw, leave it blank until you see it. Do not paste sample output from the internet.

Lab, not production. Fictional domain `corp.contoso.local`. Fictional users only. No real passwords, home IP addresses, or company tenant names in this repo.

Take every screenshot yourself, with the date visible, and save it under [docs/screenshots/](screenshots/README.md).

## What you are building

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

The server is the only domain controller. The client is a normal workstation you will use to test sign-in, the mapped drive, and Group Policy.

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

Use this plan only on the isolated virtual switch. If your hypervisor already uses 172.16.10.0/24, pick another private range and write the one you used in your notes. These are not your home LAN addresses.

| Item | Example value |
| --- | --- |
| Network | 172.16.10.0/24 |
| Mask | 255.255.255.0 |
| Domain controller name | dc01 |
| Domain controller address | 172.16.10.10 |
| DHCP scope | 172.16.10.100 through 172.16.10.200 |
| DHCP exclusion | 172.16.10.10 (the domain controller is static, so the scope must not hand that address out) |
| DNS handed to clients | 172.16.10.10 |
| Default gateway | none. This network does not route to the house. |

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

Write down the product names and build numbers from System settings after each install. That is the tools-and-versions list for the README.

Suggested screenshot, after the server install: `docs/screenshots/01-server-system.png`

## 2. Give the server a static address

On dc01, set:

- Address 172.16.10.10
- Mask 255.255.255.0
- No default gateway
- Preferred DNS 127.0.0.1 for the promotion

After the domain is promoted, set preferred DNS to 172.16.10.10 and alternate DNS to 127.0.0.1. Write down the before and after from `ipconfig /all`. Do not copy an `ipconfig` from this file. There is not one here.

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

Suggested screenshots:

- `docs/screenshots/02-server-manager-adds.png` (Server Manager showing AD DS)
- `docs/screenshots/03-dcdiag.png` (the summary you actually got, date visible)

The Active Directory PowerShell module is installed with the role. If a script says the module is missing, run:

```powershell
Import-Module ActiveDirectory
```

## 4. DHCP

Install the DHCP Server role. Authorize it in the domain when the warning appears.

Create a scope:

- Name: Lab clients
- Start: 172.16.10.100
- End: 172.16.10.200
- Mask: 255.255.255.0
- Exclusion: 172.16.10.10
- Router option: leave empty
- DNS option: 172.16.10.10
- DNS domain name: corp.contoso.local

Activate the scope. Restart the DHCP service if the scope does not look active.

Suggested screenshot: `docs/screenshots/04-dhcp-scope.png`

The client's lease is checked in the next step. Do not invent a lease time or a leased address.

## 5. Join the Windows 11 client

On the client, set the adapter to obtain an address and DNS automatically. Run `ipconfig /all`. You want a 172.16.10.x address, DHCP server 172.16.10.10, and DNS 172.16.10.10. Write down the address you actually got.

If the client does not get an address, stop and use ticket 07 after you have looked. Do not skip ahead by typing a static address that matches the server.

Join the domain:

- Settings, System, About, Domain or workgroup, Change
- Domain: `corp.contoso.local`
- Use `CORP\Administrator` for the join
- Restart

Suggested screenshots:

- `docs/screenshots/05-client-ipconfig.png`
- `docs/screenshots/06-client-domain-join.png` (System page showing the domain)

Sign in once as `CORP\Administrator` to confirm the join, then you will have normal users to sign in with.

## 6. OUs, groups, and the starter users

Create this structure. OU=Disabled and OU=Groups are extra to the three OUs in the project notes. The leaver script needs a Disabled OU. Groups are easier to find in their own OU.

```text
corp.contoso.local
  OU=Staff
  OU=Admins
  OU=Computers
  OU=Disabled
  OU=Groups
```

Commands to run on dc01, after you have read them:

```powershell
Import-Module ActiveDirectory
New-ADOrganizationalUnit -Name "Staff" -Path "DC=corp,DC=contoso,DC=local"
New-ADOrganizationalUnit -Name "Admins" -Path "DC=corp,DC=contoso,DC=local"
New-ADOrganizationalUnit -Name "Computers" -Path "DC=corp,DC=contoso,DC=local"
New-ADOrganizationalUnit -Name "Disabled" -Path "DC=corp,DC=contoso,DC=local"
New-ADOrganizationalUnit -Name "Groups" -Path "DC=corp,DC=contoso,DC=local"

New-ADGroup -Name "Helpdesk" -SamAccountName "Helpdesk" -GroupScope Global -GroupCategory Security -Path "OU=Groups,DC=corp,DC=contoso,DC=local"
New-ADGroup -Name "Finance" -SamAccountName "Finance" -GroupScope Global -GroupCategory Security -Path "OU=Groups,DC=corp,DC=contoso,DC=local"
New-ADGroup -Name "Everyone-Share" -SamAccountName "Everyone-Share" -GroupScope Global -GroupCategory Security -Path "OU=Groups,DC=corp,DC=contoso,DC=local"

redircmp "OU=Computers,DC=corp,DC=contoso,DC=local"
```

`redircmp` sends new computer accounts to OU=Computers. The client you already joined is still in the default Computers container. Move it once:

```powershell
Get-ADComputer -Identity client01 | Move-ADObject -TargetPath "OU=Computers,DC=corp,DC=contoso,DC=local" -Confirm:$false
```

If the computer name is not client01, use the name you set.

Create one lab admin by hand in OU=Admins, for example `lab.admin`, and add it to Domain Admins. Choose the password at the prompt. Do not put that password in the repo. Day-to-day lab work can use this account. The new-hire CSV does not include it, because that CSV is for OU=Staff.

Copy this repo onto dc01. In a process where script execution is allowed, from the repo root:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\scripts\New-LabUser.ps1 -CsvPath .\samples\new-hires.csv -TargetOU "OU=Staff,DC=corp,DC=contoso,DC=local" -WhatIf
```

Read the WhatIf lines and the CSV report under reports/. If they look right, run the same command without `-WhatIf`. The script asks for one temporary password and does not save it. Every new account must change that password at next logon.

Department groups, unless you pass a different map:

| Department | Groups added |
| --- | --- |
| Helpdesk | Helpdesk, Everyone-Share |
| Finance | Finance, Everyone-Share |
| Staff | Everyone-Share |

The ten people in samples/new-hires.csv are fictional. Check one of them:

```powershell
Get-ADUser -Identity a.okonkwo -Properties Department, MemberOf, PasswordLastSet, Enabled
```

Write down what that command printed.

Suggested screenshot: `docs/screenshots/07-new-user.png`

## 7. File share and NTFS

Create `C:\Shares\Company` and share it as `Company`. The UNC path is `\\dc01\Company`.

Set this design. It is the design to apply, not a result. In File Explorer, right-click `C:\Shares\Company`, open Properties, then Sharing, Advanced Sharing, Permissions for the share. Use the Security tab for NTFS. After the accounts exist, open Advanced, Effective Access, and pick one Helpdesk user and one Finance user.

| Group | Share permission | NTFS permission |
| --- | --- | --- |
| Domain Admins | Full | Full control |
| Helpdesk | Change | Modify |
| Finance | Change | Read and execute |
| Everyone-Share | Change | Read and execute |
| SYSTEM | not on the share | Full control (leave it) |

Share permissions are loose enough that NTFS makes the real decision. Helpdesk should be able to create a file. Finance should be able to open the share and should not be able to create a file. That allowed case and that denied case are ticket 05. Screenshot the Effective Access tab for each, after you have clicked it.

If inheritance on the folder fights you, that is a real break. Write it in the README after you fix it. Do not describe a fix you have not done.

Suggested screenshot: `docs/screenshots/08-effective-access.png`

## 8. Group Policy

Create and link these. Password policy has to live on the domain, not on an OU. A password policy linked only to OU=Staff does not replace the domain policy.

### Password and lockout (Default Domain Policy)

Computer Configuration, Policies, Windows Settings, Security Settings, Account Policies.

Set:

- Minimum password length: 8
- Password must meet complexity requirements: Enabled
- Account lockout threshold: 5 invalid attempts
- Account lockout duration: 15 minutes
- Reset account lockout counter after: 15 minutes

Eight characters matches the minimum the help-desk scripts accept. A workplace would often want a longer password. This is a lab.

### Mapped drive (new GPO, linked to OU=Staff)

Name: Staff Drive Map

User Configuration, Preferences, Windows Settings, Drive Maps:

- Action: Update
- Location: `\\dc01\Company`
- Drive letter: S:
- Reconnect: Yes

### Screen saver lock (new GPO, linked to OU=Staff)

Name: Staff Desktop Lock

User Configuration, Policies, Administrative Templates, Control Panel, Personalization:

- Enable screen saver: Enabled
- Password protect the screen saver: Enabled
- Screen saver timeout: 600 seconds

### Hide Control Panel (new GPO, linked to OU=Staff)

Name: Staff Hide Control Panel

User Configuration, Policies, Administrative Templates, Control Panel:

- Prohibit access to Control Panel and PC settings: Enabled

On the client, as a Staff or Helpdesk user (not as a local administrator who is exempt from user policy in some cases):

```text
gpupdate /force
gpresult /r
```

Write down which GPOs applied. Ticket 06 is the practice fault where you deny Apply Group Policy for one user and compare `gpresult /r` before and after you remove the deny.

Suggested screenshot: `docs/screenshots/09-gpresult.png`

## 9. Practice the ten tickets

Use the templates in [docs/tickets/](tickets/README.md). The faults for DHCP, DNS, a duplicate address, and a missing GPO are ones you cause on purpose, then undo. Put the client back to DHCP and back to DNS 172.16.10.10 when you are done. Do not leave the lab broken and call that the finished state.

Printer mapping (ticket 10) is optional. Share Microsoft Print to PDF as `LabPrinter` if you want a target. If you skip it, leave that ticket blank.

## 10. Snapshot

When the domain, the client join, the users, the share, and the policies work, snapshot both virtual machines in the hypervisor. Write the snapshot name and the date in the README under Snapshots. Until you do that, the README says the snapshots have not been taken.

## Copying the scripts onto the server

The tests in this repo do not need a domain. They mock the Active Directory commands. The scripts themselves do nothing useful until they run on dc01 or on a domain-joined PC with RSAT.

Copy the repo to the server. `reports/` is gitignored. A run creates that folder next to the scripts. Read the CSV report. Confirm the temporary password is not in it. Then, if you want a copy in your notes, paste the rows you need into the ticket. Do not commit the reports folder.

## Screenshot checklist

Leave these unchecked until the file exists and you took the shot.

- [ ] 01-server-system.png
- [ ] 02-server-manager-adds.png
- [ ] 03-dcdiag.png
- [ ] 04-dhcp-scope.png
- [ ] 05-client-ipconfig.png
- [ ] 06-client-domain-join.png
- [ ] 07-new-user.png
- [ ] 08-effective-access.png
- [ ] 09-gpresult.png

Add more if a ticket needs one. Keep the date visible.
