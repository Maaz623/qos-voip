# QoS-Aware Voice over UDP — System Design

## 1. Architecture Overview

The system separates call control from real-time media transport across two independent planes and connects two endpoint namespaces through a bottleneck Linux router namespace:

| Plane | Protocol | Ports | Role |
| :--- | :--- | :--- | :--- |
| **Control Plane** | TCP (newline-delimited JSON) | `5060` | Session setup (`INVITE` / `ACCEPT` / `REJECT`), codec & UDP port exchange, and teardown (`BYE` / `OK`) |
| **Media Plane** | RTP over UDP (`DSCP EF` / `0xB8`) | `8000` | Unidirectional/bidirectional 20 ms G.711 µ-law voice frames |
| **Feedback Plane** | RTCP Receiver Reports over UDP | `8001` | Periodic (1.0 s) reception quality reports (fraction lost, cumulative lost, interarrival jitter) |

### Network Topology (`netlab/`)

Three isolated Linux network namespaces emulate an enterprise VoIP path over a congested 10 Mbit/s bottleneck link:

1. **Caller (`ns-a`, `10.0.1.2/24`):** Runs `app.run_caller`, reads 8 kHz mono 16-bit PCM WAV frames, encodes G.711 µ-law, marks sockets with IPv4 TOS `0xB8` (`DSCP 46`), and transmits RTP packets every 20 ms.
2. **Router (`ns-router`, `10.0.1.1/24` & `10.0.2.1/24`):** Forwards IPv4 traffic between `veth-r1` and `veth-r2`. Traffic control (`tc`) attaches either NetEm impairments (`delay`, `jitter`, `loss`) or a 10 Mbit/s HTB scheduler on egress `veth-r2` separating `0xB8` voice packets (`class 1:10`, strict `prio 0`) from best-effort `iperf3` congestion (`class 1:20`, `prio 1`).
3. **Callee (`ns-b`, `10.0.2.2/24`):** Runs `app.run_callee`, receives RTP packets into a fixed or adaptive jitter buffer, conceals lost/late frames via PLC, writes played audio to WAV, and logs per-packet telemetry to CSV/JSON.

---

## 2. Signaling Protocol Specification (`src/signaling/`)

Call signaling uses UTF-8 newline-delimited JSON messages over TCP port `5060`. Every message is a single JSON object terminated by `\n`.

### Message Schema

| Message `type` | Direction | Required Fields | Purpose |
| :--- | :--- | :--- | :--- |
| `INVITE` | Caller -> Callee | `type`, `call_id`, `caller`, `rtp_port`, `codec` | Requests a voice session and advertises caller UDP media port and codec (`PCMU`) |
| `ACCEPT` | Callee -> Caller | `type`, `call_id`, `rtp_port`, `codec` | Accepts the call after callee's UDP media socket is bound and listening |
| `REJECT` | Callee -> Caller | `type`, `call_id`, `reason` | Declines call (e.g., busy line or unsupported codec) |
| `BYE` | Either -> Peer | `type`, `call_id` | Terminates an active session |
| `OK` | Peer -> Sender | `type`, `call_id` | Acknowledges `BYE` cleanly before closing TCP stream |

### Call Lifecycle & Race-Condition Avoidance

1. **Bind-Before-Accept:** On receiving `INVITE`, the callee invokes `on_call_start` to bind its UDP receiver socket on port `8000` *before* transmitting `ACCEPT`, eliminating initial packet drops.
2. **Tail-Drain Wait (`--bye-wait 0.15`):** After sending the final RTP frame, the caller waits 150 ms (~1 jitter-buffer depth) before sending `BYE` so in-flight packets reach the callee.
3. **Playout Grace Period (`--grace 0.3`):** Upon receiving `BYE`, the callee stops accepting new network packets, drains remaining buffered playout slots for up to 300 ms, flushes the CSV/WAV sinks, and responds with `OK`.

---

## 3. Media Packet Format & Bandwidth Budget (`src/rtp/`)

### RTP Header Layout (RFC 3550, 12 Bytes)

All multi-byte header fields use network byte order (big-endian, `!BBHII`):

| Byte Offset | Bit 0–1 | Bit 2 | Bit 3 | Bit 4–7 | Bit 8 | Bit 9–15 | Bits 16–31 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **0–3** | `V = 2` | `P = 0` | `X = 0` | `CC = 0` | `M` (1 on frame 0) | `PT = 0` (PCMU) | **Sequence Number** (16-bit, wraps mod $2^{16}$) |
| **4–7** | **RTP Timestamp** (32-bit, 8 kHz clock, $+160$ per packet, wraps mod $2^{32}$) |
| **8–11** | **SSRC** (32-bit random synchronization source identifier) |
| **12–171** | **Payload:** 160 bytes of ITU-T G.711 µ-law compressed audio (20 ms at 8,000 samples/s) |

### Wire Overhead Calculation

* **Codec payload:** $160\text{ bytes} / 0.020\text{ s} = 64.0\text{ kbit/s}$
* **IPv4 + UDP + RTP headers:** $20 + 8 + 12 = 40\text{ bytes/packet}$ ($16.0\text{ kbit/s}$)
* **Ethernet L2 framing (14 B header + 4 B FCS):** $218\text{ bytes/packet} \rightarrow \mathbf{87.2\text{ kbit/s}}$ per voice direction (less than 1% of the 10 Mbit/s bottleneck link)

### Differentiated Services (DSCP EF)

`make_udp_socket()` sets `IP_TOS = 0xB8` (`101110_00` in binary):
* **Upper 6 bits (`101110` = `46`):** Expedited Forwarding (`EF`, RFC 3246), matched by `tc u32 match ip tos 0xb8 0xfc` on `ns-router/veth-r2`.
* **Lower 2 bits (`00`):** ECN Not-ECT.

---

## 4. Jitter Buffering, PLC & E-Model Scoring (`src/jitter/`, `src/metrics/`)

### Playout Clock & Sequence Unwrapping

* **16-bit Sequence Unwrapping:** `JitterBuffer._extend()` maps 16-bit sequence numbers onto a monotonic 64-bit `ext_seq` space using signed half-window wraparound detection (`0x8000`).
* **Playout Anchor:** The first arriving packet sets `base_seq = ext_seq` and `base_time = arrival_time + delay_s`. Every subsequent frame $n$ is due at:
  $$t_{\text{due}}(n) = \text{base\_time} + (n - \text{base\_seq}) \times 0.020\text{ s}$$
* Packets arriving after $t_{\text{due}}(n)$ are counted as `late` and discarded rather than stalling real-time audio.

### Fixed vs. Adaptive Buffer Modes

* **Fixed (`fixed:<ms>`):** Holds `delay_ms` constant (evaluated at `40 ms`, `80 ms`, and `120 ms`).
* **Adaptive (`adaptive:<init>:<min>:<max>`):** Tracks RFC 3550 smoothed interarrival jitter $J_i = J_{i-1} + \frac{|D(i-1, i)| - J_{i-1}}{16}$, raises target delay immediately when late arrivals occur, and decays gradually toward `min_ms` during stable intervals.

### Packet Loss Concealment (`src/jitter/plc.py`)

When `pop()` encounters an empty slot (`lost` or `late`):
1. **1st consecutive missing frame:** Repeats the previous decoded 160-sample PCM frame to preserve pitch continuity.
2. **Subsequent consecutive missing frames:** Linearly attenuates amplitude across consecutive losses until fading cleanly to silence (`0`), avoiding harsh clicks or buzzes.

### Objective Quality Scoring (`src/metrics/emodel.py`)

Call quality is scored using the simplified ITU-T G.107 / G.113 narrowband E-model:
$$R = R_0 - I_d(d) - I_{e,\text{eff}}(P_{pl})$$
where $R_0 = 93.2$, $d = \text{OWD}_{\text{mean}} + \text{buffer\_ms} + 20\text{ ms}$ (with the conversational delay knee at $177.3\text{ ms}$), and $I_{e,\text{eff}} = 95 \cdot \frac{P_{pl}}{P_{pl} + 25.1}$ for G.711 with PLC (`Bpl = 25.1`), converted to MOS on the $[1.0, 4.5]$ scale.
