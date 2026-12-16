# Homelab

**Work in progress**

I am rebuilding my homelab by hand. I am not using AI tools or scripts written by AI to manage it, because I want to understand every piece.

## Current hardware and what works
- **Proxmox VE 9** on a Lenovo M710q (7th-gen i5, 16 GB).
- **Tailscale** on the host as a break-glass remote path.
- **Cloudflare Tunnel** with a Cloudflare Access policy (email allowlist, MFA and a country rule). I built it, then retired it in November to rebuild from scratch.

## Lessons from running it
- A bad `fstab` entry for a backup disk put the host into emergency mode after a power loss. I recovered it from the console.
- Backups were silently filling the root disk because the backup disk was not mounted. I found it, cleaned it up.
- A Tailscale subnet router did not work until I enabled IP forwarding.

## Next
OPNsense with VLAN zones, a self-hosted single sign-on service, a Git server, monitoring with Wazuh, backups, and a second Proxmox node. I will add each piece here when it is built.
