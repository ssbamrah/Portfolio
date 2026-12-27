#!/usr/bin/env bash
# Revoke a certificate (lost laptop, staff leaving, replaced server cert) and publish a new CRL.
# Usage: sudo /opt/police-ca/scripts/40-revoke.sh <name> [reason]
#   reason (optional): keyCompromise | superseded | cessationOfOperation | affiliationChanged
# Then copy out/r2-crl/crl.pem to r2 (both OpenVPN instances use crl-verify).

. "$(dirname "$0")/common.sh"
need_root
need_pki

if [ $# -lt 1 ]; then
    echo "Usage: $0 <name> [reason]" >&2
    exit 1
fi
name="$1"
check_name "$name"

if [ $# -ge 2 ]; then
    easyrsa revoke "$name" "$2"
else
    easyrsa revoke "$name"
fi

"$SCRIPT_DIR/41-gen-crl.sh"
echo "Revoked $name. Its old delivery folder under $OUT_DIR is left in place for the record."
