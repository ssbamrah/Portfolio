# Remote Access and PKI

**Course project · November 2026** · Seneca Polytechnic

I added secure remote access and HTTPS to the DMZ network from my [previous project](../dmz-ips-waf/): an OpenVPN gateway that gives different users access to different zones, a hardened jump box, and my own certificate authority so that every web server uses HTTPS. I then attacked the network with a man-in-the-middle and a Kerberos golden-ticket attack and showed how the defences stop them.

## What I built
- **OpenVPN.** UDP 1194, AES-256-GCM with tls-crypt, certificate authentication. Employees and admins get different address pools and different zone access through per-user client configuration. The edge router forwards only the VPN port to it.
- **Jump box.** The only host the internal router lets into the internal zones. It uses SSH keys plus Google Authenticator TOTP, no password login, and `auditd` records the commands. A user of one role who tries to reach another role's zone is dropped and logged.
- **PKI.** An easy-rsa root CA on the management VM, a certificate revocation list (revoking a certificate then makes a login fail), and the CA certificate pushed to Windows machines by Group Policy.
- **HTTPS everywhere.** nginx in front of the WAF serves TLS 1.2 and 1.3 only with SNI and redirects 80 to 443. The internal Apache site uses mod_ssl.
- **Ansible roles** for the PKI, OpenVPN, jump box and HTTPS. A second run changed nothing.

## Attacks and defences
- **ARP spoofing man-in-the-middle** with bettercap captured a cleartext login over HTTP. Over HTTPS with my CA, the forged certificate was rejected.
- **DNS spoofing** worked at the name-resolution step, but certificate validation stopped credential theft.
- **Golden ticket** with mimikatz worked against the baseline Active Directory. A double reset of the `krbtgt` account invalidated the forged tickets.

## Results
All 10 business-requirement tests and all 10 security tests passed, backed by 27 screenshots.

## What I noticed while checking my own report
- The Jump Box is a deliberate exception to the rule that the DMZ cannot reach the internal network. I accepted that risk and offset it with keys, TOTP, auditing and logging.
- My own edge scan showed more open ports than the requirement text listed. The extras are what I would expect from the earlier lab, though I did not confirm each one.
- Some figure numbers and a test line in my report did not match the evidence, and I noted those inconsistencies.

## Screenshots

**Analyst VPN.** Connected as the remote user, pinging the tunnel gateway and reaching the web server over HTTPS.
![Analyst VPN connected](screenshots/analyst-vpn.png)

**Admin VPN.** The admin tunnel reaches the jump box on SSH, but a request to the web server times out.
![Admin VPN with limited access](screenshots/admin-vpn-limited-access.png)

**DNS spoofing.** During the attack, a name lookup returns the attacker's address.
![DNS spoofing result](screenshots/dns-spoofing.png)

---

<sub>Educational lab in an isolated, virtualised environment.</sub>
