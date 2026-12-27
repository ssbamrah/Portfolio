# Police Station Secure Network

**Course project · December 2026** · Seneca Polytechnic

I designed and built a segmented network for a fictitious police station and its cyber crime unit. It has 8 security zones, 12 virtual machines across 2 PCs, two Ubuntu routers running OSPF, default-deny nftables firewalls on the routers and Linux hosts, Windows Firewall on the Windows hosts, Active Directory with role-based access, a write-once evidence vault, remote access over OpenVPN, a phone reporting line, and Wazuh and Suricata monitoring. I also tested it and wrote a risk assessment.

The organisation is fictitious. I built and attacked everything in my own lab. Nothing was aimed at a real police system.

![Network diagram](network-diagram.png)

The zone, VLAN and address tables are in [addressing-table.md](addressing-table.md).

The service setup files and host firewall automation are in [configs/](configs/README.md).

---

## Contents
1. [What I built](#what-i-built)
2. [Network design](#network-design)
3. [Firewalls and automation](#firewalls-and-automation)
4. [Identity and access](#identity-and-access)
5. [Evidence vault](#evidence-vault)
6. [Case Viewer](#case-viewer)
7. [Remote access](#remote-access)
8. [Public reporting portal and phone line](#public-reporting-portal-and-phone-line)
9. [Monitoring](#monitoring)
10. [Testing](#testing)
11. [Risk and vulnerability assessment](#risk-and-vulnerability-assessment)
12. [Problems I hit and what I learned](#problems-i-hit-and-what-i-learned)
13. [As built versus the design](#as-built-versus-the-design)

---

## What I built

| Area | Result |
|---|---|
| Platform | 2 PCs (16 GB each), VMware Workstation, 12 VMs |
| Zones | 8 zones: EXTERNAL, DMZ, VOICE, MONITORING, INTERNAL, USERS, SECURE, MGMT, plus a transit VLAN and 2 VPN address pools |
| Routing | 2 Ubuntu routers, FRRouting OSPF with MD5 authentication on the router-to-router link, Open vSwitch with real 802.1Q VLANs |
| Firewalls | nftables default-deny on both routers (configured by hand) and every Linux VM, Windows Firewall on the Windows hosts; I used Ansible and Jinja2 to configure and maintain the firewalls on the hosts |
| Identity | Active Directory with 8 role groups |
| Evidence | Write-once Samba vault with SHA-256 integrity checks and an audit log |
| Remote access | OpenVPN needing a certificate, an AD password and a TOTP code, with separate analyst and admin tunnels |
| Monitoring | Wazuh (agents on all hosts) and Suricata inline IPS |
| Assessment | 30 test cases plus fuzzing, a NIST SP 800-30r1 risk assessment with 18 risks, and a CIS Controls v8 mapping |

## Network design

- **Zones.** Each zone is a VLAN; the VLAN ID is the third octet of its subnet. I used Open vSwitch on each router as a Layer-3 switch, because the course does not accept separate VMware networks as VLANs.
- **Routers.** R1 is the edge router on PC 1 and the only way to the internet. r2 is the internal router on PC 2. Both run FRRouting.
- **OSPF.** Area 0 is the transit link between the two PCs, area 1 is the PC 1 zones, area 2 is the PC 2 zones. MD5 authentication protects the link between the two routers (area 0). R1 originates the default route.
- **DHCP and DNS.** DHCP runs on the routers (dnsmasq). Active Directory DNS runs on dc01. r2 runs Unbound for internet names, and R1 runs an authoritative-only public DNS instance.
- **Time.** chrony throughout, synchronised from R1.
- **Names.** The domain is `police.internal` and the public portal is `report.police.test`. I chose `.internal` and `.test` because `.local` clashes with mDNS on Ubuntu and `.test` can never belong to anyone else.

I wrote down the decisions I rejected as well. I kept the VPN on r2 rather than a separate VPN VM, accepted that as a limitation, and kept DHCP on the routers because Microsoft advises against running it on a domain controller.

## Firewalls and automation

- Both routers filter with nftables, default deny, with logged drops. R1 does NAT for every zone and forwards only the portal port and the two VPN ports inward.
- I used Ansible on the management VM (mgmt01) to configure and maintain the firewalls on the hosts: one Jinja2 nftables template for Linux, and Windows Firewall rules for Windows, which block inbound traffic by default and allow outbound. The routers are not hosts; I configured their firewalls by hand.
- On the Linux hosts, each ruleset is validated with `nft -c` and loaded with an automatic **180-second rollback**, so a bad rule cannot lock me out.
- Ansible Vault holds the secrets.
- SSH to hosts is allowed only from mgmt01 (and one admin workstation), and mgmt01 is reachable only through the admin VPN.
- A timed **maintenance window** (a set on both routers) lets the isolated hosts reach update sites for a limited time, then closes again.

## Identity and access

- Active Directory on Windows Server (dc01) with DNS, GPO and LDAPS using a certificate from my own CA.
- 8 role groups, for example analysts, supervisors, IT admins, front desk, dispatch and officers. A group decides which systems a person can reach, in the network firewall and in the applications.
- Linux workstations join the domain with realmd and SSSD. Sign-in is allowed for domain users except service accounts, and only IT admins get sudo.
- Admin accounts are separate from everyday accounts.

## Evidence vault

vault01 is a Samba domain member in the SECURE zone.

- Evidence can be written from the forensic workstation, but a file becomes **read-only after a short delay and cannot be deleted** (Samba worm module).
- Every access is logged by `full_audit`, with SMB3 encryption and signing required.
- Each evidence file has a SHA-256 hash that can be checked later.
- A separate read-only share is offered to remote analysts over the VPN.
- I shortened the lock delay to 3 minutes for the demo; the design value was one hour.

## Case Viewer

case01 holds a MariaDB database and a Flask web app, the Case Viewer.

- Staff sign in with their AD account.
- The app uses separate database accounts: one that sees everything, one that cannot see youth records, and an insert-only account for the public portal.
- A **youth-record** flag restricts who can see a case, in line with the Youth Criminal Justice Act idea of limiting access.
- An insert-only **audit table** records who opened or changed each case.
- A hash check flags evidence whose stored hash no longer matches. My sample data includes one deliberately tampered record to prove it.
- A station records view and a calls-for-service board use the same pattern for other staff groups.

## Remote access

r2 runs two OpenVPN servers:

| Tunnel | Port | Group | Reaches |
|---|---|---|---|
| Analyst | UDP 1194 | analysts | the Case Viewer, the read-only evidence share, DNS and the phone system |
| Admin | UDP 1195 | IT admins | mgmt01 over SSH only |

A login needs a client certificate, the AD password (checked over LDAPS through SSSD/PAM) and a TOTP code, plus an AD group check. Certificates come from my own CA (easy-rsa) with a revocation list. I tested the admin tunnel from an external test VM.

## Public reporting portal and phone line

- **Portal.** A public page in the DMZ takes crime reports over HTTPS (nginx with a certificate from my CA). A forwarder copies each report every minute into the case database over TLS using an insert-only account. Analysts see new reports in the Case Viewer and can turn them into a case, pass them on or dismiss them.
- **Phone line.** An Asterisk PBX (PJSIP with SIP over TLS and SRTP) runs in the VOICE zone. It registers to a free SIP provider, plays a menu, rings a dispatcher softphone, or records a spoken note that is saved as text. fail2ban guards SIP sign-in.

## Monitoring

- **Wazuh** manager on monitor01 with agents on all 11 other hosts, my own decoders and rules (for example firewall drop bursts, Case Viewer sign-in failures, evidence-share refusals and deletions, SIP authentication failures), and a dashboard certificate from my CA.
- **Suricata** runs inline as an IPS on R1 (ET Open rules plus my own local rules). It is set to fail open so an IPS fault cannot take the network down.

## Testing

- **30 test cases:** 28 passed, 1 failed, 1 was not run.
  - The failure (ST-03): the portal keeps a copy of reports in the DMZ, which the design said it should not. I recorded it as a finding.
  - The test that was not run (ST-02) covers file upload, which the portal does not have.
- **Fuzzing:** the report form with ffuf and SecLists, the Case Viewer (about 2,400 requests), and SIP with sipp and svcrash. None produced a server error or a crash.
- Functional tests covered routing, DHCP, DNS, the firewall paths, the VPN, the vault lock, the portal-to-case flow and the phone calls.

## Risk and vulnerability assessment

- **Risk assessment:** NIST SP 800-30r1, 18 risks, none left at High after controls. Controls are mapped to CIS Controls v8.
- **Vulnerability assessment:** I used the Wazuh vulnerability detector and the Wazuh CIS benchmark checks. They reported about 31,000 package vulnerability states (roughly 660 Critical and 11,900 High, mostly on stock Ubuntu packages) and CIS scores of about 47 to 53% on Ubuntu and about 30% on Windows. I did not run Nessus or OWASP ZAP in this project.

## Problems I hit and what I learned

- **A firewall change locked me out.** The first host firewall apply on case01 hung: the SSH session I used was not tracked by connection tracking under the old ruleset, so replies were dropped by the new one. The 180-second rollback restored access, which proved the rollback. I fixed the template to allow SSH replies.
- **DNS broke when VMware's NAT resolver was used.** It returns answers that fail DNSSEC checks, so every internet name failed. I pointed R1's forwarder at public resolvers instead.
- **A file permission stopped DNS.** A resolver config directory had mode 700, so systemd-resolved never read it.
- **Snapshots can freeze a router.** A memory snapshot froze R1 for four minutes, OSPF dropped and PC 2 lost its internet. After that I snapshot routers without memory.
- **RAM was tight.** With all 8 VMs on PC 2 running, the host paged heavily and some VMs stalled. I kept the heavy VMs off unless I was testing them.
- **Secrets leak in screenshots.** A TOTP setup key appeared in a screenshot, so I replaced it and treated the old one as exposed.
- **Small facts matter.** A stale DNS name, a missing default route and a Windows UAC split session each cost me time. I wrote each fix into the build notes so it is repeatable.

## As built versus the design

The design asked for more than I finished. These are the differences:

- **No web application firewall and no ClamAV scanning on the portal, and no file upload.** The design had them; I did not build them in this project.
- **Phone number.** The phone line uses a free SIP account, not a paid phone number.
- **One domain controller.** Industry runs at least two; I accepted this and kept a snapshot.
- **No disk encryption, and lab-grade credentials.** I accepted these limits for the lab and listed them in the report.
- **Vulnerability findings are all still open.** I assessed them but did not patch them.
- **Router rules are hand-managed.** The routers are not hosts and their firewalls were configured by hand; I used Ansible to configure and maintain the firewalls on the Linux and Windows hosts.

## Screenshots

**Public reporting portal.**
![Reporting portal](screenshots/reporting-portal.png)

**Case Viewer sign-in.** Staff sign in with their Active Directory account.
![Case Viewer sign-in](screenshots/case-viewer-sign-in.png)

**Wazuh overview.** All 11 agents active.
![Wazuh overview](screenshots/wazuh-overview.png)

---

<sub>Educational lab built in a private, virtualised environment. No real organisation, system or data was involved.</sub>
