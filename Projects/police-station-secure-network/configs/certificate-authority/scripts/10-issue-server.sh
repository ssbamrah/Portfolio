#!/usr/bin/env bash
# Issue (or re-package) one server certificate and build its delivery folder.
# Usage: sudo /opt/police-ca/scripts/10-issue-server.sh <name> <subjectAltName> [extra]
#   extra: pfx | tc:<tls-crypt key name> | -     (see certs.list)
# Example:
#   sudo ./10-issue-server.sh case01.police.internal "DNS:case01.police.internal,DNS:case01,IP:10.10.10.20" -
# Output: /opt/police-ca/out/<name>/ with <name>.crt, <name>.key, <name>-fullchain.crt, ca.crt
#         (+ <name>.pfx or tc.key)

. "$(dirname "$0")/common.sh"
need_root
need_pki

if [ $# -lt 2 ]; then
    echo "Usage: $0 <name> <subjectAltName> [pfx|tc:<key>|-]" >&2
    exit 1
fi

name="$1"
san="$2"
extra="${3:--}"
check_name "$name"

crt="$EASYRSA_PKI/issued/$name.crt"
key="$EASYRSA_PKI/private/$name.key"

if [ -f "$crt" ]; then
    echo "$name already issued; re-packaging only. To replace it, revoke it first (40-revoke.sh)."
else
    echo "Issuing $name with SAN $san (enter the CA passphrase when asked)."
    easyrsa --subject-alt-name="$san" build-server-full "$name" nopass
fi

dest="$OUT_DIR/$name"
install -d -m 0700 "$dest"
openssl x509 -in "$crt" -out "$dest/$name.crt"
install -m 0600 "$key" "$dest/$name.key"
install -m 0644 "$EASYRSA_PKI/ca.crt" "$dest/ca.crt"
cat "$dest/$name.crt" "$dest/ca.crt" > "$dest/$name-fullchain.crt"

case "$extra" in
    pfx)
        "$SCRIPT_DIR/30-export-pfx.sh" "$name"
        ;;
    tc:*)
        tc_name="${extra#tc:}"
        check_name "$tc_name"
        if [ ! -f "$TC_DIR/$tc_name.key" ]; then
            echo "Missing $TC_DIR/$tc_name.key. Run 05-gen-tls-crypt.sh first." >&2
            exit 1
        fi
        install -m 0600 "$TC_DIR/$tc_name.key" "$dest/tc.key"
        install -m 0644 "$EASYRSA_PKI/crl.pem" "$dest/crl.pem"
        ;;
    -|"")
        ;;
    *)
        echo "Unknown extra '$extra' (use pfx, tc:<key> or -)." >&2
        exit 1
        ;;
esac

echo
echo "Check:"
openssl x509 -in "$dest/$name.crt" -noout -subject -enddate -ext subjectAltName,extendedKeyUsage
openssl verify -CAfile "$dest/ca.crt" "$dest/$name.crt"
ls -l "$dest"
