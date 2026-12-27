#!/bin/bash
# /usr/local/sbin/update-sites.sh
# R1 - resolves the update site names in /etc/r1/update-sites.txt and adds their IPv4
# addresses to the nftables set "inet filter update_sites" (UPDATE_SITES in R-07, R-07b,
# R-07d and R1's own apt). Run by update-sites.timer every 15 minutes and after nftables
# loads. Addresses are only added, never removed, until the ruleset is reloaded.
# R1 resolves through systemd-resolved, which can differ from the resolvers instance B uses
# for the clients, and CDNs (Windows Update above all) can hand out other addresses.
set -u

LIST=/etc/r1/update-sites.txt
ADDRS=""
COUNT=0

[ -r "$LIST" ] || { logger -t update-sites "missing $LIST"; exit 1; }

while read -r name _; do
  case "$name" in
    ""|\#*) continue ;;
  esac
  for ip in $(getent ahostsv4 "$name" | awk '{print $1}' | sort -u); do
    ADDRS="$ADDRS $ip"
  done
done < "$LIST"

ADDRS=$(echo $ADDRS | tr ' ' '\n' | sort -u | paste -sd, -)

if [ -n "$ADDRS" ]; then
  COUNT=$(echo "$ADDRS" | tr ',' '\n' | wc -l)
  nft add element inet filter update_sites "{ $ADDRS }"
fi

logger -t update-sites "added $COUNT addresses to inet filter update_sites"
echo "added $COUNT addresses to inet filter update_sites"
