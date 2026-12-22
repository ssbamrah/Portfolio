#!/bin/bash
# /usr/local/sbin/ovs-l3.sh
# r2 - builds or re-applies the OVS bridge, access ports and SVIs, and sets the
# SVI gateway IPs. Run at every boot by ovs-l3.service (Lab 2 pattern).
# Safe to run again: --may-exist and "ip addr replace" make it idempotent.
# Each SVI reuses the MAC of its physical NIC, so VMware needs no promiscuous mode.
set -euo pipefail

BR=br-lan
BR_MAC=XX:XX:XX:XX:02:00

# Physical NICs, renamed by netplan (01-r2.yaml) from their fixed VMware MACs.
TRANSIT_NIC=nic88    # VMnet10, transit to R1, VLAN 88, XX:XX:XX:XX:88:02
INTERNAL_NIC=nic10   # VMnet11, INTERNAL, VLAN 10,    XX:XX:XX:XX:10:01
SECURE_NIC=nic40     # VMnet12, SECURE, VLAN 40,      XX:XX:XX:XX:40:01
USERS_NIC=nic50      # VMnet14, USERS, VLAN 50,       XX:XX:XX:XX:50:01
MGMT_NIC=nic80       # VMnet13, MGMT, VLAN 80,        XX:XX:XX:XX:80:01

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

add_svi vlan88 88 $TRANSIT_NIC  192.168.88.2/30
add_svi vlan10 10 $INTERNAL_NIC 10.10.10.1/24
add_svi vlan40 40 $SECURE_NIC   10.10.40.1/24
add_svi vlan50 50 $USERS_NIC    10.10.50.1/24
add_svi vlan80 80 $MGMT_NIC     10.10.80.1/24
