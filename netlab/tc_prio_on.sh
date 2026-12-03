#!/usr/bin/env bash
# Rate-limits router egress to 10 Mbit/s and gives DSCP EF (TOS 0xB8) strict priority (prio 0).
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run as root: sudo $0" >&2
    exit 1
fi

RATE="${1:-10mbit}"

ip netns exec ns-router tc qdisc del dev veth-r2 root 2>/dev/null || true
ip netns exec ns-router tc qdisc add dev veth-r2 root handle 1: htb default 20
ip netns exec ns-router tc class add dev veth-r2 parent 1: classid 1:1 htb rate "$RATE" ceil "$RATE"

# Band 0 (prio 0): Expedited Forwarding voice traffic (DSCP 46 -> TOS 0xB8, mask 0xFC ignores ECN bits)
ip netns exec ns-router tc class add dev veth-r2 parent 1:1 classid 1:10 htb rate 2mbit ceil "$RATE" prio 0
ip netns exec ns-router tc qdisc add dev veth-r2 parent 1:10 handle 10: pfifo limit 50

# Band 1 (prio 1): Default best-effort traffic
ip netns exec ns-router tc class add dev veth-r2 parent 1:1 classid 1:20 htb rate 8mbit ceil "$RATE" prio 1
ip netns exec ns-router tc qdisc add dev veth-r2 parent 1:20 handle 20: pfifo limit 50

ip netns exec ns-router tc filter add dev veth-r2 protocol ip parent 1: prio 1 u32 \
    match ip tos 0xb8 0xfc flowid 1:10

echo "Strict priority enabled on ns-router/veth-r2 ($RATE, EF 0xB8 -> 1:10)"