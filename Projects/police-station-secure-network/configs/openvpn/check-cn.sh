#!/bin/sh
# OpenVPN client-connect check (runs as nobody):
# the certificate CN must be <pool>-<user name the client logged in with>, so a valid certificate
# of one person cannot be used with another person's AD login.
case "$config" in
    *analyst*) prefix="analyst-" ;;
    *admin*)   prefix="admin-" ;;
    *) echo "check-cn: unknown instance $config" >&2; exit 1 ;;
esac
user=$(printf '%s' "$username" | tr 'A-Z' 'a-z')
if [ "$common_name" = "${prefix}${user}" ]; then
    exit 0
fi
echo "check-cn: certificate $common_name does not belong to $user, connection refused" >&2
exit 1
