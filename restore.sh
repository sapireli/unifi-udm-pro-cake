#!/bin/sh
# Restore the service files from the persistent UniFi data directory.
set -eu

cd /data/unifi-cake
test -x apply-cake.sh
sh -n apply-cake.sh
test -s unifi-cake.service
test -s unifi-cake.timer

install -m 644 unifi-cake.service unifi-cake.timer /etc/systemd/system/
systemctl daemon-reload
systemctl start unifi-cake.service
systemctl enable --now unifi-cake.timer
systemctl is-active unifi-cake.timer
