#!/usr/bin/env bash
# Export an issued certificate, its key and the CA as a PFX for Windows (dc01, for01).
# You are asked for an export password; give it to whoever imports the PFX, never by e-mail.
# Usage: sudo /opt/police-ca/scripts/30-export-pfx.sh <name>
# Output: /opt/police-ca/out/<name>/<name>.pfx
#
# 3DES/SHA1 PFX encryption is used on purpose: older Windows builds cannot import the
# AES-256 PFX files that OpenSSL 3 writes by default. The PFX only protects the key while it is
# copied; after import it is deleted.

. "$(dirname "$0")/common.sh"
need_root
need_pki

if [ $# -ne 1 ]; then
    echo "Usage: $0 <name>" >&2
    exit 1
fi
name="$1"
check_name "$name"

crt="$EASYRSA_PKI/issued/$name.crt"
key="$EASYRSA_PKI/private/$name.key"
dest="$OUT_DIR/$name"
if [ ! -f "$crt" ]; then
    echo "$name is not issued yet." >&2
    exit 1
fi
install -d -m 0700 "$dest"

echo "Export password for $name.pfx:"
openssl pkcs12 -export \
    -in "$crt" -inkey "$key" -certfile "$EASYRSA_PKI/ca.crt" \
    -name "$name" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
    -out "$dest/$name.pfx"
chmod 0600 "$dest/$name.pfx"
echo "Wrote $dest/$name.pfx"
