# Homelab

**Work in progress**

I am rebuilding my homelab by hand, because I want to understand every piece.

## Current hardware and what works
- **Proxmox VE 9** on a Lenovo M710q (7th-gen i5, 16 GB, always on) and a Dell OptiPlex 5060 (32 GB, woken over the network when needed).
- An **OPNsense** firewall on each server, with four VLAN zones and rules that block traffic between zones unless I allow it.
- A **WireGuard** tunnel between the two sites that only the management zone may cross.
- **Tailscale** for remote access.
- **AdGuard Home** for DNS, **Nginx Proxy Manager** for HTTPS, **Authentik** for single sign-on, plus Forgejo, Vaultwarden, Uptime Kuma and Homepage.
- Monitoring (started): a **Wazuh** server, Grafana, Loki and Prometheus, with Discord alerts.
- Earlier setup: **Cloudflare Tunnel** with a Cloudflare Access policy (email allowlist, MFA and a country rule). I retired it in November to rebuild from scratch.

## Lessons from running it
- A bad `fstab` entry for a backup disk put the host into emergency mode after a power loss. I recovered it from the console.
- Backups were silently filling the root disk because the backup disk was not mounted. I found it and cleaned it up.
- A Tailscale subnet router did not work until I enabled IP forwarding.
- A new firewall rule set was saved but not in effect, so a blocked zone could still get through. My tests caught it and applying the rules again fixed it.
- On my phone, local names worked only some of the time because a second, public DNS server was answering first. I removed it.

## Next
The Wazuh indexer and dashboard, agents on my machines and Suricata, then a practice attack lab to see what gets caught. A honeypot comes last. I will add each piece here when it is built.
