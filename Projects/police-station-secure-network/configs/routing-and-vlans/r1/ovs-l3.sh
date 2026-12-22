#!/bin/bash
# /usr/local/sbin/ovs-l3.sh
# R1 - builds or re-applies the OVS bridge, access ports and SVIs, and sets the
# SVI gateway IPs. Run at every boot by ovs-l3.service (Lab 2 pattern, same as r2).
# Safe to run again: --may-exist and "ip addr replace" make it idempotent.
# Each SVI reuses the MAC of its physical NIC, so VMware needs no promiscuous mode.
# nicext (EXTERNAL, 203.0.113.1/24) and nicwan (WAN, DHCP) are NOT in OVS: netplan
# configures them, and this script never touches them.
set -euo pipefail

BR=br-lan
BR_MAC=XX:XX:XX:XX:01:00

# Physical NICs, renamed by netplan (01-r1.yaml) from their fixed VMware MACs.
TRANSIT_NIC=nic88    # VMnet10, transit to r2, VLAN 88, XX:XX:XX:XX:88:01
DMZ_NIC=nic20        # VMnet2, DMZ, VLAN 20,            XX:XX:XX:XX:20:01
VOICE_NIC=nic30      # VMnet3, VOICE, VLAN 30,          XX:XX:XX:XX:30:01
MON_NIC=nic60        # VMnet4, MONITORING, VLAN 60,     XX:XX:XX:XX:60:01

ovs-vsctl --may-exist add-br $BR -- set bridge $BR other-config:hwaddr="\"$BR_MAC\""

# add_svi <svi> <vlan> <physical nic> <address/prefix>
add_svi () {
  local mac
  mac=$(cat /sys/class/net/$3/address)
  ovs-vsctl --may-exist add-port $BR $3 -- set port $3 vlan_mode=access tag=$2
  ovs-vsctl --may-exist add-port $BR $1 -- set port $1 vlan_mode=access tag=$2 -- set interface $1 type=internal mac="\"$mac\""
  ip addr flush dev $3
  ip link set $3 up
  ip link set $1 up
  ip addr replace $4 dev $1
}

add_svi vlan88 88 $TRANSIT_NIC 192.168.88.1/30
add_svi vlan20 20 $DMZ_NIC     172.16.20.1/24
add_svi vlan30 30 $VOICE_NIC   10.10.30.1/24
add_svi vlan60 60 $MON_NIC     10.10.60.1/24
