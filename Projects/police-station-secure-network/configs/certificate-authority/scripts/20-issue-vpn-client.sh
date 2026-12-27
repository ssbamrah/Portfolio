#!/usr/bin/env bash
# Issue an OpenVPN client certificate and build a one-file .ovpn profile for it.
# Usage: sudo /opt/police-ca/scripts/20-issue-vpn-client.sh <analyst|admin> <ad-username> [pass]
#   analyst -> UDP 1194, VPN-ANALYST (GG-Analysts)
#   admin   -> UDP 1195, VPN-ADM (GG-IT-Admins, adm- accounts)
#   pass    -> protect the client key with a passphrase (default: no key passphrase; the
#              login still needs the AD password + TOTP + AD group on r2)
# The certificate CN is <pool>-<ad-username>, for example analyst-jsmith or admin-adm-admin3.
# Output: /opt/police-ca/out/clients/<cn>/<cn>.ovpn

. "$(dirname "$0")/common.sh"
need_root
need_pki

if [ $# -lt 2 ]; then
    echo "Usage: $0 <analyst|admin> <ad-username> [pass]" >&2
    exit 1
fi

pool="$1"
user="$2"
keypass="${3:-}"

case "$pool" in
    analyst) port=1194; server_cn=r2-vpn-analyst; tc=vpn-analyst ;;
    admin)   port=1195; server_cn=r2-vpn-admin;   tc=vpn-admin ;;
    *) echo "Pool must be analyst or admin." >&2; exit 1 ;;
esac

if [[ ! "$user" =~ ^[a-z0-9._-]+$ ]]; then
    echo "Use the AD logon name in lower case (letters, digits, dot, dash, underscore)." >&2
    exit 1
fi
if [ "$pool" = "admin" ] && [[ "$user" != adm-* ]]; then
    echo "VPN-ADM is for adm- accounts only (GG-IT-Admins)." >&2
    exit 1
fi

cn="$pool-$user"
check_name "$cn"

if [ ! -f "$TC_DIR/$tc.key" ]; then
    echo "Missing $TC_DIR/$tc.key. Run 05-gen-tls-crypt.sh first." >&2
    exit 1
fi

if [ -f "$EASYRSA_PKI/issued/$cn.crt" ]; then
    echo "$cn already issued; rebuilding the profile only."
elif [ "$keypass" = "pass" ]; then
    easyrsa build-client-full "$cn"
else
    easyrsa build-client-full "$cn" nopass
fi

dest="$OUT_DIR/clients/$cn"
install -d -m 0700 "$dest"
profile="$dest/$cn.ovpn"

{
    sed -e "s/@VPN_IP@/$VPN_PUBLIC_IP/" \
        -e "s/@PORT@/$port/" \
        -e "s/@SERVER_CN@/$server_cn/" \
        "$SCRIPT_DIR/client.ovpn.tmpl"
    echo "<ca>"
    cat "$EASYRSA_PKI/ca.crt"
    echo "</ca>"
    echo "<cert>"
    openssl x509 -in "$EASYRSA_PKI/issued/$cn.crt"
    echo "</cert>"
    echo "<key>"
    cat "$EASYRSA_PKI/private/$cn.key"
    echo "</key>"
    echo "<tls-crypt>"
    cat "$TC_DIR/$tc.key"
    echo "</tls-crypt>"
} > "$profile"
chmod 0600 "$profile"

openssl x509 -in "$EASYRSA_PKI/issued/$cn.crt" -noout -subject -enddate -ext extendedKeyUsage
echo "Profile: $profile"
echo "Deliver it with 50-stage-for-delivery.sh clients/$cn, then delete the staged copy."
