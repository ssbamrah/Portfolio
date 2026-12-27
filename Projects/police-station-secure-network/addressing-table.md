# Police Station Secure Network: addressing tables

Companion to `network-diagram.png`. The diagram's router-detail table is written out here so the picture can stay uncluttered. Domain: `police.internal` (public portal `report.police.test`). Everything not listed as allowed is denied and logged. PC 1 hosts R1 and the zones behind it; PC 2 hosts r2 and its zones.

## Zones

| Zone | VLAN | VMware network | PC | OSPF area | Subnet | Gateway | Hosts |
|---|---|---|---|---|---|---|---|
| EXTERNAL (untrusted) | none (outside OVS) | VMnet1 | 1 | 1 | 203.0.113.0/24 | 203.0.113.1 (R1) | ext01 203.0.113.20, kali01 203.0.113.30 (test VMs) |
| DMZ (semi-trusted) | 20 | VMnet2 | 1 | 1 | 172.16.20.0/24 | 172.16.20.1 (R1, SVI vlan20) | portal01 172.16.20.10 |
| VOICE (restricted) | 30 | VMnet3 | 1 | 1 | 10.10.30.0/24 | 10.10.30.1 (R1, SVI vlan30) | pbx01 10.10.30.10 |
| MONITORING | 60 | VMnet4 | 1 | 1 | 10.10.60.0/24 | 10.10.60.1 (R1, SVI vlan60) | monitor01 10.10.60.10 |
| INTERNAL (trusted) | 10 | VMnet11 | 2 | 2 | 10.10.10.0/24 | 10.10.10.1 (r2, SVI vlan10) | dc01 10.10.10.10 (static), case01 10.10.10.20 |
| USERS (internal users) | 50 | VMnet14 | 2 | 2 | 10.10.50.0/24 | 10.10.50.1 (r2, SVI vlan50) | ws01, ws02 (Dispatcher): DHCP 10.10.50.100 to .150 |
| SECURE (highly restricted) | 40 | VMnet12 | 2 | 2 | 10.10.40.0/24 | 10.10.40.1 (r2, SVI vlan40) | vault01 10.10.40.10, for01 10.10.40.20 |
| MGMT (admin only) | 80 | VMnet13 | 2 | 2 | 10.10.80.0/24 | 10.10.80.1 (r2, SVI vlan80) | mgmt01 10.10.80.10 |

Other networks:

| Network | VLAN | VMware network | Addressing | Notes |
|---|---|---|---|---|
| Transit | 88 | VMnet10 (bridged, direct cable between the two PCs) | 192.168.88.0/30: R1 .1, r2 .2 | OSPF area 0, MD5, point-to-point |
| WAN | n/a | VMnet8 (NAT, not in OVS) | DHCP from VMware NAT | R1 only; the single internet exit |
| VPN-ANALYST | n/a | tun0 on r2 | 10.10.70.0/24 (r2 10.10.70.1) | UDP 1194, group GG-Analysts |
| VPN-ADM | n/a | tun1 on r2 | 10.10.71.0/24 (r2 10.10.71.1) | UDP 1195, group GG-IT-Admins, reaches mgmt01:22 only |

VLAN ID is the third octet of each 10.10.x.0/24 subnet. Hosts get static addresses through DHCP reservations on the router that serves their zone, except dc01 (static) and the USERS pool.

## Routers

| | R1 (edge router, PC 1, 2 GB) | r2 (internal router, PC 2, 1 GB) |
|---|---|---|
| OVS bridge `br-lan` access ports | VMnet2 to VLAN 20, VMnet3 to VLAN 30, VMnet4 to VLAN 60, VMnet10 to VLAN 88 | VMnet10 to VLAN 88, VMnet11 to VLAN 10, VMnet14 to VLAN 50, VMnet12 to VLAN 40, VMnet13 to VLAN 80 |
| Not in OVS | VMnet1 EXTERNAL, VMnet8 WAN (NAT) | no WAN NIC; internet goes through R1 |
| SVIs and other interfaces | vlan20 172.16.20.1/24, vlan30 10.10.30.1/24, vlan60 10.10.60.1/24, vlan88 192.168.88.1/30, ext 203.0.113.1/24, WAN by DHCP | vlan88 192.168.88.2/30, vlan10 10.10.10.1/24, vlan50 10.10.50.1/24, vlan40 10.10.40.1/24, vlan80 10.10.80.1/24, tun0 10.10.70.1, tun1 10.10.71.1 |
| Routing | FRR OSPF areas 0 and 1 (MD5) plus default route | FRR OSPF areas 0 and 2 (MD5) plus VPN pools |
| Firewall | nftables default-deny, NAT for all zones, DNAT 443 to portal01 and UDP 1194/1195 to r2 | nftables default-deny, `maint_window` |
| Other services | Suricata inline IPS (NFQUEUE, fail-open), dnsmasq DHCP and public DNS (authoritative only), chrony, Wazuh agent | OpenVPN x2 with SSSD/PAM (AD password + TOTP), dnsmasq DHCP for all PC 2 zones, Unbound and chrony (both via R1), Wazuh agent |

The OVS bridge on each router works as a Layer-3 switch: the VMware adapters are untagged access ports and the SVIs hold the gateway addresses.
