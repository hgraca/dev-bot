---
date: 2026-12-17
keywords: ["k8s", "coturn", "turn", "loopback-peers", "k3d"]
---

## Coturn advertising a loopback alias needs --allow-loopback-peers

When a coturn pod advertises relay candidates on a loopback alias (e.g. `--external-ip=127.0.0.x/<pod-ip>` so a local k3d host port mapping reaches the pod), peer permissions and relay sends target 127.0.0.0/8 addresses. Coturn's `good_peer_addr` rejects loopback peers unless `--allow-loopback-peers` is set, so TURN allocations succeed but relayed media is dropped. The coturn binary also carries a file capability: with `allowPrivilegeEscalation: false` and `capabilities.drop: [ALL]`, exec fails with EPERM unless `NET_BIND_SERVICE` is added back. Probe a UDP-only coturn with `turnutils_stunclient -p 3478 <pod-ip>` rather than a TCP socket probe; keep the relay range bounded and `--max-allocate-lifetime` short so abandoned clients release ports.
