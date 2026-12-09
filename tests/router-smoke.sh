#!/bin/sh
# Run as root on a Linux host with CAKE, IFB and network namespace support.
set -eu

apply=${1:-/data/unifi-cake/apply-cake.sh}
ns=unifi-cake-test-$$
ip netns add "$ns"
trap 'ip netns del "$ns"' EXIT
ip netns exec "$ns" sh -eu -s "$apply" <<'TEST'
provision() {
    wan=$1
    download=$2
    ip link add "$wan" type dummy
    ip link add "$download" type ifb
    ip link set "$wan" up
    ip link set "$download" up
    tc qdisc add dev "$wan" ingress
    tc filter add dev "$wan" parent ffff: protocol all u32 match u32 0 0 \
        action mirred egress redirect dev "$download"
    tc qdisc add dev "$wan" root handle 1: htb default 1
    tc class add dev "$wan" parent 1: classid 1:1 htb rate 23Mbit
    tc qdisc add dev "$download" root handle 1: htb default 1
    tc class add dev "$download" parent 1: classid 1:1 htb rate 535Mbit
}

provision testwan0 ifbtestwan0
provision testwan1 testdown1
provision testwan2 ifbtestwan2
export CAKE_WANS='missingwan testwan0::21Mbit testwan1:testdown1'
"$1"

for download in ifbtestwan0 testdown1; do
    tc qdisc show dev "$download" |
        grep -E '^qdisc cake .*bandwidth 535Mbit diffserv4 dual-dsthost nat wash ingress no-ack-filter .*overhead 22 mpu 64'
done
tc qdisc show dev testwan0 |
    grep -E '^qdisc cake .*bandwidth 21Mbit diffserv4 dual-srchost nat nowash ack-filter .*overhead 22 mpu 64'
tc qdisc show dev testwan1 |
    grep -E '^qdisc cake .*bandwidth 23Mbit diffserv4 dual-srchost nat nowash ack-filter .*overhead 22 mpu 64'
tc qdisc show dev testwan2 | grep '^qdisc htb '
tc filter show dev testwan1 parent ffff: | grep -F 'Egress Redirect to device testdown1)'

before=$(tc qdisc show)
"$1"
[ "$before" = "$(tc qdisc show)" ]
printf '%s\n' 'PASS: two WANs converted, missing and unselected WANs skipped, repeat run preserved the queues.'
TEST
