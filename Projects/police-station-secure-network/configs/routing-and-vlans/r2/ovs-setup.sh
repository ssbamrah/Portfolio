#!/bin/bash
# /usr/local/sbin/ovs-setup.sh
# r2 - one-time OVS build. Run once, as root, from the VMware console (not SSH):
#   sudo bash /usr/local/sbin/ovs-setup.sh
# Before running: the temporary NAT adapter is removed, 01-r2.yaml is in
# place and r2 was rebooted so the NICs carry the names nic88/nic10/nic40/nic50/nic80;
# ovs-l3.sh, ovs-l3.service and the three after-ovs.conf drop-ins are copied into place.
# The bridge, ports and SVIs themselves are built by ovs-l3.sh, so boot and setup
# always use the same values.
set -euo pipefail

L3=/usr/local/sbin/ovs-l3.sh
NETPLAN=/etc/netplan/01-r2.yaml

for f in $L3 $NETPLAN /etc/systemd/system/ovs-l3.service; do
  [ -f "$f" ] || { echo "Missing $f - copy it into place first."; exit 1; }
done
command -v ovs-vsctl >/dev/null || { echo "openvswitch-switch is not installed."; exit 1; }

# Read the NIC names from ovs-l3.sh so both scripts always agree.
eval "$(grep -E '^[A-Z]+_NIC=[a-z0-9]+' $L3 | sed 's/#.*//')"

# Fixed VMware MACs (scheme XX:XX:XX:XX:<VLAN>:<host>), as in 01-r2.yaml.
declare -A WANT=(
  [TRANSIT_NIC]=XX:XX:XX:XX:88:02
  [INTERNAL_NIC]=XX:XX:XX:XX:10:01
  [SECURE_NIC]=XX:XX:XX:XX:40:01
  [USERS_NIC]=XX:XX:XX:XX:50:01
  [MGMT_NIC]=XX:XX:XX:XX:80:01
)

echo "Checking NIC names and MACs:"
for v in TRANSIT_NIC INTERNAL_NIC SECURE_NIC USERS_NIC MGMT_NIC; do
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
  printf '  %-13s %-6s %s OK\n' "$v" "$n" "$have"
done

# Backup of the current network config.
mkdir -p /root/backup
cp -a /etc/netplan /root/backup/netplan.$(date +%Y%m%d-%H%M%S)

# Stop cloud-init from rewriting netplan, and move any other netplan files away.
if [ -d /etc/cloud ]; then
  echo 'network: {config: disabled}' > /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg
fi
for f in /etc/netplan/*.yaml; do
  [ "$f" = "$NETPLAN" ] && continue
  mv "$f" /root/backup/
  echo "Moved $f to /root/backup/"
done
chmod 600 $NETPLAN
chmod 755 $L3

systemctl enable --now openvswitch-switch
netplan apply

systemctl daemon-reload
systemctl enable ovs-l3.service
systemctl restart ovs-l3.service

echo
ovs-vsctl show
echo
ip -br addr
echo
echo "Done. Expected: IPs only on vlan88/vlan10/vlan40/vlan50/vlan80, none on the nic* ports."
