#!/usr/bin/env bash
# Shared settings for the Police-CA scripts. Sourced by the other scripts, not run on its own.

set -euo pipefail
umask 077

CA_DIR=/opt/police-ca
SCRIPT_DIR="$CA_DIR/scripts"
OUT_DIR="$CA_DIR/out"
TC_DIR="$CA_DIR/tls-crypt"
CERTS_LIST="$CA_DIR/certs.list"
STAGE_DIR=/home/svc-ansible/cert-staging

# Address the VPN clients connect to (R1 DNAT 203.0.113.1 -> r2, rule R-02).
VPN_PUBLIC_IP=203.0.113.1

export EASYRSA=/usr/share/easy-rsa
export EASYRSA_PKI="$CA_DIR/pki"
export EASYRSA_VARS_FILE="$CA_DIR/vars"
EASYRSA_BIN="$EASYRSA/easyrsa"

need_root() {
    if [ "$(id -u)" -ne 0 ]; then
        echo "Run this script with sudo." >&2
        exit 1
    fi
}

need_pki() {
    if [ ! -f "$EASYRSA_PKI/ca.crt" ]; then
        echo "No CA yet in $EASYRSA_PKI. Run 00-init-ca.sh first." >&2
        exit 1
    fi
}

check_name() {
    if [[ ! "$1" =~ ^[A-Za-z0-9._-]+$ ]]; then
        echo "Bad name '$1': use letters, digits, dot, dash or underscore only." >&2
        exit 1
    fi
}

# Every easy-rsa call runs in batch mode (no "type yes to continue" prompts).
# The CA passphrase is still asked for each signing.
easyrsa() {
    "$EASYRSA_BIN" --batch "$@"
}
