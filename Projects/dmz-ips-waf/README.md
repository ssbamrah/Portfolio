# DMZ with IPS and WAF

**Course project · November 2026** · Seneca Polytechnic

I built a DMZ where every connection from outside ends before it reaches the internal network. Traffic from the internet passes an nftables edge firewall, a Suricata inline IPS and an nginx reverse proxy with a ModSecurity web application firewall (WAF), and only then reaches two deliberately vulnerable web apps. I exploited those apps first, then blocked the attacks.

## Design

| Piece | Role |
|---|---|
| Edge router (R1) | nftables, default drop. It forwards only TCP 80 and 8081 to the IPS host. Traffic from the external side or the DMZ toward the internal network is logged and dropped. OSPF between the routers. |
| IPS host | Suricata 7 inline on NFQUEUE, with my own rules |
| WAF host | nginx with libmodsecurity 3 and the OWASP Core Rule Set 3.3.5, rule engine On, plus my own rules loaded before the CRS |
| Targets host | DVWA and OWASP Juice Shop in Docker. They are reachable only through the WAF. |
| Management VM | Ansible runs the playbooks that build the firewalls, the WAF and the Windows and client settings |

## What I wrote
- **5 Suricata signatures:** SQL injection (drop), cross-site scripting (drop), path traversal (drop), command injection (alert only), and a SYN-rate threshold (drop).
- **5 ModSecurity rules** loaded ahead of the CRS: SQL injection, XSS, path traversal, command injection and scanner user-agents. I removed one CRS rule (920350) that blocked normal lab traffic.
- **Idempotent Ansible playbooks** that deploy the WAF. A second run of the WAF playbook changed nothing.

## Results
- All 10 business-requirement tests and all 10 security tests passed, backed by 35 screenshots.
- I exploited 10 critical web vulnerabilities in the two target apps and mitigated them with the IPS and WAF layers.

## Problems I solved
- ModSecurity was in detection-only mode, so nothing was blocked until I set the engine to On.
- My custom rules had to load before the CRS to take effect.
- A wrong Suricata rule path, a queue service that was not enabled at boot, Docker ports that were not published, and a slow first start of Juice Shop each looked like a network fault before I found the real cause.

## Where it falls short
- WinRM to the Windows host ran over HTTP in this lab.
- The routers were configured by hand rather than with Ansible.
- I ran the WAF tests from the IPS host's shell so the IPS would not block them, so the two layers were tested separately rather than together.
- The command-injection signature only alerts. The SYN rule was tested with a SYN flood rather than a scan.

## Screenshots

**Edge router rules.** NAT forwards only the allowed web ports, and everything else is dropped.
![Edge router nftables rules](screenshots/edge-firewall-rules.png)

**WAF in blocking mode.** The ModSecurity engine is on; an SQL injection request returns 403 and a normal request returns 302.
![WAF blocking an SQL injection](screenshots/waf-blocks-sqli.png)

**Targets reached through the WAF.** DVWA and OWASP Juice Shop.
![DVWA and Juice Shop](screenshots/dvwa-juice-shop.png)

---

<sub>Educational lab in an isolated, virtualised environment.</sub>
