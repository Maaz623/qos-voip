#!/usr/bin/env bash
set -euo pipefail
if [[ $EUID -ne 0 ]]; then echo "Run as root: sudo $0" >&2; exit 1; fi
ip netns exec ns-router tc qdisc del dev veth-r2 root 2>/dev/null || true
if [[ "${1:-}" == "clear" ]]; then
    echo "Cleared netem on ns-router/veth-r2"
    exit 0
fi
DELAY="${1:?Usage: $0 <delay_ms> <jitter_ms> <loss_pct> | clear}"
JITTER="${2:?Usage: $0 <delay_ms> <jitter_ms> <loss_pct> | clear}"
LOSS="${3:?Usage: $0 <delay_ms> <jitter_ms> <loss_pct> | clear}"
ip netns exec ns-router tc qdisc add dev veth-r2 root netem \
    delay "${DELAY}ms" "${JITTER}ms" loss "${LOSS}%"
echo "NetEm set on ns-router/veth-r2: delay=${DELAY}ms jitter=${JITTER}ms loss=${LOSS}%"
