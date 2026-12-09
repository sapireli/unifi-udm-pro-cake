#!/bin/sh
set -efu

shape() {
    device=$1
    direction=$2
    isolation=$3
    markings=$4
    ack_policy=$5
    queues=$(tc qdisc show dev "$device") || return 1
    printf '%s\n' "$queues" | grep -Eq '^qdisc htb 1: root([[:space:]]|$)' || return 0
    rate=$(tc class show dev "$device" classid 1:1 |
        awk '$1 == "class" && $2 == "htb" && $3 == "1:1" {
            for (i = 4; i <= NF; i++) {
                if ($i == "root") root = 1
                if ($i == "rate") rate = $(i + 1)
                if ($i == "ceil") ceil = $(i + 1)
            }
            if (root && rate == ceil) print rate
        }')
    printf '%s\n' "$rate" | grep -Eq '^[0-9]+([.][0-9]+)?[KMG]?bit$' || return 1
    if [ -n "$6" ]; then
        rate=$6
    fi
    printf '%s\n' "$rate" | grep -Eq '^[0-9]+([.][0-9]+)?[KMG]?bit$' || return 1
    tc qdisc replace dev "$device" root cake bandwidth "$rate" overhead "$overhead" mpu "$mpu" noatm \
        nat "$direction" "$isolation" diffserv4 "$markings" "$ack_policy" || return 1
    printf 'CAKE on %s at %s\n' "$device" "$rate"
}

result=0
# Each entry is WAN[:download-device[:upload-rate[:framing]]].
for profile in ${CAKE_WANS:-eth8}; do
    IFS=: read -r wan download upload_rate framing <<EOF
$profile
EOF
    download=${download:-ifb$wan}
    if ! printf '%s\n' "$wan" "$download" | awk '
        !/^[[:alnum:]_][[:alnum:]_.-]*$/ || length > 15 { bad = 1 }
        END { exit bad }
    ' || { [ -n "$upload_rate" ] && ! printf '%s\n' "$upload_rate" | grep -Eq '^[0-9]+([.][0-9]+)?[KMG]?bit$'; }; then
        printf 'Invalid CAKE WAN profile: %s\n' "$profile" >&2
        result=1
        continue
    fi
    case "${framing:-cable}" in
        cable) overhead=22; mpu=64 ;;
        cable-fast) overhead=42; mpu=84 ;;
        fiber) overhead=44; mpu=84 ;;
        cellular) overhead=38; mpu=84 ;;
        *)
            printf 'Unknown CAKE framing preset: %s\n' "$framing" >&2
            result=1
            continue
            ;;
    esac
    # Wait for UniFi to provision each WAN independently.
    filters=$(tc filter show dev "$wan" parent ffff: 2>/dev/null) || continue
    case "$filters" in
        *"Egress Redirect to device $download)"*) ;;
        *) continue ;;
    esac
    shape "$download" ingress dual-dsthost wash no-ack-filter "" || result=1
    shape "$wan" egress dual-srchost nowash ack-filter "$upload_rate" || result=1
done
exit "$result"
