#!/usr/bin/env bash
# Rate-limits router egress (veth-r2 -> ns-b) to 10 Mbit/s with a single FIFO queue.
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run as root: sudo $0" >&2
    exit 1
fi

RATE="${1:-10mbit}"

ip netns exec ns-router tc qdisc del dev veth-r2 root 2>/dev/null || true
ip netns exec ns-router tc qdisc add dev veth-r2 root handle 1: htb default 1
ip netns exec ns-router tc class add dev veth-r2 parent 1: classid 1:1 htb rate "$RATE" ceil "$RATE"
ip netns exec ns-router tc qdisc add dev veth-r2 parent 1:1 handle 10: pfifo limit 50

echo "Bottleneck set on ns-router/veth-r2 ($RATE, FIFO)"