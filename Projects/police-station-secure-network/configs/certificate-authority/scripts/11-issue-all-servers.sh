#!/usr/bin/env bash
# Issue every server certificate listed in /opt/police-ca/certs.list.
# Certificates that already exist are only re-packaged. You type the CA passphrase once per new
# certificate and an export password for each PFX.
# Usage: sudo /opt/police-ca/scripts/11-issue-all-servers.sh

. "$(dirname "$0")/common.sh"
need_root
need_pki

if [ ! -f "$CERTS_LIST" ]; then
    echo "Missing $CERTS_LIST" >&2
    exit 1
fi

# The list is read on file descriptor 3, so the passphrase prompts still read from the keyboard.
while IFS='|' read -r name san extra usedby <&3; do
    case "$name" in
        ""|"#"*) continue ;;
    esac
    echo
    echo "---- $name ($usedby)"
    "$SCRIPT_DIR/10-issue-server.sh" "$name" "$san" "$extra"
done 3< "$CERTS_LIST"

echo
echo "Done. Delivery folders:"
ls -1 "$OUT_DIR"
