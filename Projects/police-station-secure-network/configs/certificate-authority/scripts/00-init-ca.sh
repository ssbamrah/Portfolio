#!/usr/bin/env bash
# Create the Police-CA PKI once. The CA key is protected by a passphrase you type twice.
# Usage: sudo /opt/police-ca/scripts/00-init-ca.sh

. "$(dirname "$0")/common.sh"
need_root

if [ -e "$EASYRSA_PKI" ]; then
    echo "$EASYRSA_PKI already exists. Refusing to overwrite an existing CA." >&2
    exit 1
fi
if [ ! -f "$EASYRSA_VARS_FILE" ]; then
    echo "Missing $EASYRSA_VARS_FILE. Copy the vars file there first." >&2
    exit 1
fi

install -d -m 0700 "$CA_DIR" "$OUT_DIR" "$TC_DIR"

easyrsa init-pki
echo
echo "Choose the CA key passphrase now (long, written down for the unit supervisor)."
easyrsa --req-cn="Police-CA" build-ca
echo
echo "First CRL (you will be asked for the CA passphrase):"
easyrsa gen-crl

chmod 0700 "$EASYRSA_PKI" "$EASYRSA_PKI/private"
chmod 0600 "$EASYRSA_PKI/private/ca.key"

echo
echo "Police-CA created:"
openssl x509 -in "$EASYRSA_PKI/ca.crt" -noout -subject -issuer -dates
openssl x509 -in "$EASYRSA_PKI/ca.crt" -noout -fingerprint -sha256
echo "Write the SHA-256 fingerprint in the logbook. Every host that trusts Police-CA should show it."
