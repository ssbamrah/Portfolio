#!/usr/bin/env bash
# Build a fresh CRL (valid EASYRSA_CRL_DAYS = 180 days) and put it in out/r2-crl/crl.pem.
# Run it after every revoke and at least every 5 months: OpenVPN rejects ALL clients once the CRL
# it uses has expired.
# Usage: sudo /opt/police-ca/scripts/41-gen-crl.sh

. "$(dirname "$0")/common.sh"
need_root
need_pki

easyrsa gen-crl

install -d -m 0700 "$OUT_DIR/r2-crl"
install -m 0644 "$EASYRSA_PKI/crl.pem" "$OUT_DIR/r2-crl/crl.pem"
openssl crl -in "$OUT_DIR/r2-crl/crl.pem" -noout -lastupdate -nextupdate
echo "Copy $OUT_DIR/r2-crl/crl.pem to r2 and restart both OpenVPN instances."
