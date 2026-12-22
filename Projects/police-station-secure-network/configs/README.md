# Configuration files

Setup files from the lab build, grouped by service. Passwords and keys are not included, and MAC addresses and account names have been replaced with placeholders.

Ansible was used for configuring and maintaining the firewalls on the hosts. r1 and r2 are not hosts; their firewalls were configured by hand.

The files in `evidence-vault/`, `openvpn/` and `case-viewer/` were written out from the build's templates and values, with `CHANGE-ME` in place of each secret. They are not copies taken from the running servers. The files in `asterisk/` were exported from the PBX, with credentials, account names and the voicemail PIN replaced.

| Folder | What is in it |
|---|---|
| [host-firewalls-ansible/](host-firewalls-ansible/) | `site.yml` playbook, the Linux nftables role with its Jinja2 template and automatic rollback, and the Windows Firewall role. The inventory is not published. |
| [router-firewalls/](router-firewalls/) | Hand-written nftables rulesets for R1 and r2, the R1 rule that passes traffic to the IPS, and the script and timer that fill the update-site address set |
| [routing-and-vlans/](routing-and-vlans/) | FRRouting OSPF, netplan, Open vSwitch VLAN scripts and kernel routing settings for each router |
| [dns/](dns/) | dnsmasq public DNS and forwarder on R1, Unbound and resolver settings on r2 |
| [dhcp/](dhcp/) | dnsmasq DHCP on both routers |
| [time/](time/) | chrony on both routers |
| [ids-ips/](ids-ips/) | Suricata inline IPS settings and local rules |
| [active-directory/](active-directory/) | Numbered PowerShell scripts for the domain controller: AD DS, DNS, time, password policy, users and groups, GPOs, WinRM over HTTPS and LDAPS. `00-config.ps1` holds the shared settings. |
| [certificate-authority/](certificate-authority/) | easy-rsa settings and scripts for the lab CA, including the OpenVPN client profile template |
| [openvpn/](openvpn/) | The analyst and admin OpenVPN servers on r2, their PAM files (TOTP, then AD password and group), SSSD and the certificate-to-user check |
| [evidence-vault/](evidence-vault/) | Samba shares with write-once and audit settings, Kerberos, audit logging and folder permissions on vault01 |
| [case-viewer/](case-viewer/) | MariaDB settings, schemas and least-privilege grants, nginx and the service unit on case01. The application code is not included. |
| [asterisk/](asterisk/) | PBX on pbx01: PJSIP over TLS with SRTP, the SIP provider trunk, the call menu and spoken-note dialplan, voicemail, RTP and the fail2ban jail. Certificates, recorded prompts and the transcription script are not included. |
| [web-portal/](web-portal/) | nginx TLS front end and the service that forwards portal reports to the case database |
| [monitoring/](monitoring/) | Custom Wazuh decoders and rules |
