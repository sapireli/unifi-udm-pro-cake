#!/bin/sh
set -eu

if [ "$#" -ne 1 ]; then
    printf 'Usage: %s root@ROUTER_IP\n' "$0" >&2
    exit 2
fi

cd "$(dirname "$0")"
# The SSH client prompts for the router password or uses a configured key.
COPYFILE_DISABLE=1 tar -cf - apply-cake.sh restore.sh unifi-cake.service unifi-cake.timer |
    ssh -- "$1" '
        set -eu
        stage=$(mktemp -d)
        trap '\''rm -rf "$stage"'\'' EXIT
        tar -xf - -C "$stage"
        sh -n "$stage/apply-cake.sh"
        sh -n "$stage/restore.sh"
        install -d -m 755 /data/unifi-cake
        install -m 755 "$stage/apply-cake.sh" "$stage/restore.sh" /data/unifi-cake/
        install -m 644 "$stage/unifi-cake.service" "$stage/unifi-cake.timer" /data/unifi-cake/
        /data/unifi-cake/restore.sh
        tc qdisc show | awk '"'"'$1 == "qdisc" && $2 == "cake"'"'"'
        cd /data/unifi-cake
        sha256sum apply-cake.sh restore.sh unifi-cake.service unifi-cake.timer
    '
