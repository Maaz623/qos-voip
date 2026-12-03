#!/usr/bin/env bash
# Starts an iperf3 server in ns-b (if needed) and blasts 12 Mbit/s UDP from ns-a (120% of 10 Mbit/s).
# Usage: sudo ./netlab/iperf_load.sh [duration_sec]
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run as root: sudo $0" >&2
    exit 1
fi

DURATION="${1:-35}"

if ! ip netns exec ns-b pgrep -f "iperf3 -s" >/dev/null 2>&1; then
    ip netns exec ns-b iperf3 -s -D
    sleep 0.3
fi

exec ip netns exec ns-a iperf3 -c 10.0.2.2 -u -b 12M -l 1200 -t "$DURATION"