#!/usr/bin/env bash
# Create one tls-crypt key per OpenVPN instance on r2 (existing keys are kept).
# r2 drops any packet not signed with this key before TLS starts (Rev 3, remote access section).
# Usage: sudo /opt/police-ca/scripts/05-gen-tls-crypt.sh

. "$(dirname "$0")/common.sh"
need_root

install -d -m 0700 "$TC_DIR"

for inst in vpn-analyst vpn-admin; do
    key="$TC_DIR/$inst.key"
    if [ -f "$key" ]; then
        echo "Keeping existing $key"
    else
        openvpn --genkey tls-crypt "$key"
        echo "Created $key"
    fi
    chmod 0600 "$key"
done

ls -l "$TC_DIR"
