#!/bin/bash
# /usr/local/sbin/ovs-setup.sh
# R1 - one-time OVS build. Run once, as root:
#   sudo bash /usr/local/sbin/ovs-setup.sh
# Before running: 01-r1.yaml is in place, the installer's netplan file is
# moved away and R1 was rebooted, so the NICs carry the names nic88/nic20/nic30/nic60/nicext/
# nicwan; ovs-l3.sh, ovs-l3.service and the after-ovs.conf drop-ins are copied into place.
# Unlike r2's script, this one does NOT run "netplan apply": the Step 2 reboot already applied
# netplan, and R1 is managed over SSH on nicwan during the build, so the WAN link must not
# bounce. The bridge, ports and SVIs are built by ovs-l3.sh, so boot and setup always use the
# same values. nicext and nicwan are only checked, never changed.
set -euo pipefail

L3=/usr/local/sbin/ovs-l3.sh
NETPLAN=/etc/netplan/01-r1.yaml

for f in $L3 $NETPLAN /etc/systemd/system/ovs-l3.service; do
  [ -f "$f" ] || { echo "Missing $f - copy it into place first."; exit 1; }
done
command -v ovs-vsctl >/dev/null || { echo "openvswitch-switch is not installed."; exit 1; }

# Read the OVS NIC names from ovs-l3.sh so both scripts always agree.
eval "$(grep -E '^[A-Z]+_NIC=[a-z0-9]+' $L3 | sed 's/#.*//')"
EXT_NIC=nicext
WAN_NIC=nicwan

# Fixed VMware MACs (scheme XX:XX:XX:XX:<VLAN>:<host>), as in 01-r1.yaml.
declare -A WANT=(
  [TRANSIT_NIC]=XX:XX:XX:XX:88:01
  [DMZ_NIC]=XX:XX:XX:XX:20:01
  [VOICE_NIC]=XX:XX:XX:XX:30:01
  [MON_NIC]=XX:XX:XX:XX:60:01
  [EXT_NIC]=XX:XX:XX:XX:01:01
  [WAN_NIC]=XX:XX:XX:XX:08:01
)

echo "Checking NIC names and MACs:"
for v in TRANSIT_NIC DMZ_NIC VOICE_NIC MON_NIC EXT_NIC WAN_NIC; do
  n=${!v}
  if [ ! -e /sys/class/net/$n ]; then
    echo "  $n does not exist. Reboot after copying $NETPLAN, then check 'ip -br link'."
    exit 1
  fi
  have=$(cat /sys/class/net/$n/address)
  if [ "$have" != "${WANT[$v]}" ]; then
    echo "  $n has MAC $have, expected ${WANT[$v]}. Check the VM's network adapters."
    exit 1
  fi
  printf '  %-12s %-7s %s OK\n' "$v" "$n" "$have"
done

# Other netplan files must be gone (Step 2), or they may configure a NIC twice.
for f in /etc/netplan/*.yaml; do
  if [ "$f" != "$NETPLAN" ]; then
    echo "  $f still exists. Move it to /root/backup/ and reboot."
    exit 1
  fi
done

# Backup of the current network config.
mkdir -p /root/backup
cp -a /etc/netplan /root/backup/netplan.$(date +%Y%m%d-%H%M%S)
chmod 600 $NETPLAN
chmod 755 $L3

systemctl enable --now openvswitch-switch

systemctl daemon-reload
systemctl enable ovs-l3.service
systemctl restart ovs-l3.service

echo
ovs-vsctl show
echo
ip -br addr
echo
echo "Done. Expected: 192.168.88.1/30 on vlan88, 172.16.20.1/24 on vlan20, 10.10.30.1/24 on"
echo "vlan30, 10.10.60.1/24 on vlan60, 203.0.113.1/24 on nicext, a DHCP address on nicwan,"
echo "and no IP on nic88/nic20/nic30/nic60."
