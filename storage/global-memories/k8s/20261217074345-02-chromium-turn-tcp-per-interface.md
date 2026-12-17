---
date: 2026-12-17
keywords: ["k8s", "turn", "chromium", "webrtc", "k3d"]
---

## Chromium allocates a TURN relay per network interface over TCP

Advertising a TURN server with both `?transport=udp` and `?transport=tcp` makes Chromium gather a TCP TURN allocation for every local network interface, on top of UDP allocations, so a host with several interfaces or VPNs can consume about 8-10 relay ports per PeerConnection. Against a small bounded relay range published through k3d host mappings this exhausts the range during gathering, leaving later PeerConnections with no relay candidates. Advertise only `?transport=udp` when the relay range is bounded, size the range for the expected call (a two-party call took roughly 8-12 allocations), and keep allocation lifetimes short so crashed clients free their ports.
