#!/usr/bin/env bash
# Encrypted offline backup of the CA (PKI, tls-crypt keys, vars, certs.list) with age.
# The age public key of the unit supervisor goes in /opt/police-ca/backup-recipient.txt
# (one "age1..." line). Only the matching private key, kept offline, can decrypt the backup.
# Usage: sudo /opt/police-ca/scripts/60-backup-ca.sh
# Output: /opt/police-ca/backup/police-ca-<date>.tar.age  (copy it to offline media)

. "$(dirname "$0")/common.sh"
need_root
need_pki

recipients="$CA_DIR/backup-recipient.txt"
if [ ! -s "$recipients" ]; then
    echo "Put the supervisor's age public key in $recipients first." >&2
    exit 1
fi

install -d -m 0700 "$CA_DIR/backup"
outfile="$CA_DIR/backup/police-ca-$(date +%Y%m%d-%H%M).tar.age"
tar -C "$CA_DIR" -cf - pki tls-crypt vars certs.list | age -R "$recipients" -o "$outfile"
chmod 0600 "$outfile"
ls -l "$outfile"
sha256sum "$outfile"
echo "Record the SHA-256 in the logbook, copy the file to offline media, then delete it here."
