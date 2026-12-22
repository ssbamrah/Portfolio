#!/usr/bin/env bash
# Copy one delivery folder to svc-ansible's staging folder so it can be sent with scp or Ansible.
# The CA folder itself stays root-only.
# Usage: sudo /opt/police-ca/scripts/50-stage-for-delivery.sh <folder under out/>
#   examples: case01.police.internal   r2-vpn-analyst   clients/admin-adm-admin3
# Delete the staged copy after delivery:  rm -rf /home/svc-ansible/cert-staging/<folder>

. "$(dirname "$0")/common.sh"
need_root

if [ $# -ne 1 ]; then
    echo "Usage: $0 <folder under $OUT_DIR>" >&2
    exit 1
fi
rel="$1"
if [[ "$rel" == *..* ]] || [[ ! "$rel" =~ ^[A-Za-z0-9._/-]+$ ]]; then
    echo "Bad folder name '$rel'." >&2
    exit 1
fi
src="$OUT_DIR/$rel"
if [ ! -d "$src" ]; then
    echo "No such folder: $src" >&2
    exit 1
fi

base="$(basename "$rel")"
install -d -m 0700 -o svc-ansible -g svc-ansible "$STAGE_DIR"
rm -rf "${STAGE_DIR:?}/$base"
cp -r "$src" "$STAGE_DIR/$base"
chown -R svc-ansible:svc-ansible "$STAGE_DIR/$base"
chmod 0700 "$STAGE_DIR/$base"
find "$STAGE_DIR/$base" -type f -exec chmod 0600 {} +
ls -l "$STAGE_DIR/$base"
echo "Staged in $STAGE_DIR/$base. Remove it once the files are on the target host."
