# QoS-Aware Voice over UDP

Real-time G.711 µ-law VoIP system with TCP call signaling, RTP/RTCP media transport, fixed and adaptive jitter buffers, packet loss concealment (PLC), DSCP Expedited Forwarding (`EF` / `0xB8`), and Linux network-namespace evaluation.

## 1. System Prerequisites

Tested on Ubuntu/Debian Linux with `sudo` access for network namespaces and traffic control (`tc`):

```bash
sudo apt-get update
sudo apt-get install -y python3 python3-venv iproute2 iperf3 tcpdump
```

## 2. Python Environment Setup

Create a virtual environment, install dependencies, and run the test suite:

```bash
python3 -m venv .venv
.venv/bin/pip install --upgrade pip
.venv/bin/pip install -r requirements.txt
PYTHONPATH=. .venv/bin/pytest -v
```

## 3. Network Namespace Setup

Create the three isolated network namespaces (`ns-a` <-> `ns-router` <-> `ns-b`):

```bash
sudo ./netlab/topo_up.sh
```

Verify connectivity across `ns-router`:

```bash
sudo ip netns exec ns-a ping -c 3 10.0.2.2
```

Tear down the namespaces when finished:

```bash
sudo ./netlab/topo_down.sh
```

## 4. Running a Test Call

Start the callee in `ns-b` and place a call from `ns-a`:

```bash
sudo ip netns exec ns-b .venv/bin/python -m app.run_callee \
    --buffer fixed:80 --out-prefix results/test_call --once &
sleep 0.5

sudo ip netns exec ns-a .venv/bin/python -m app.run_caller \
    --peer 10.0.2.2 --wav samples/speech_8k.wav \
    --bye-wait 0.15 --out-prefix results/test_call
```

Score the trace across multiple jitter buffer depths:

```bash
.venv/bin/python -m app.report --prefix results/test_call --buffer-ms 40 80 120
```

## 5. Running the Experiment Matrix & Plots

Run the NetEm impairment and DSCP priority congestion sweeps, then generate figures in `docs/figures/`:

```bash
sudo .venv/bin/python -m experiments.run_matrix
.venv/bin/python -m experiments.plots
```