#!/usr/bin/env bash
# Resets router egress to the 10 Mbit/s single-FIFO baseline (no DSCP priority).
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "$DIR/tc_bottleneck.sh" "${1:-10mbit}"