---
date: 2026-12-20
keywords: ["k8s", "k3d", "traefik", "client-ip", "x-forwarded-for"]
aliases: ["k3d proxy X-Forwarded-For", "traefik sees 198.18.0.2", "ip allowlist cannot tell lan from loopback"]
trigger-on: ["traefik-ipallowlist-local", "k3d-edge-proxy-client-address"]
---

## k3d's edge proxy is an L4 stream proxy, so Traefik sees one peer IP

k3d publishes ports through `k3d-<cluster>-serverlb`, an nginx **stream** (TCP) proxy: it forwards
raw bytes and adds no `X-Forwarded-For`. Traefik therefore sees every request from the proxy's own
address (the k3d network gateway, e.g. `198.18.0.2`) — no matter which host IP or client sent it. A
Traefik `ipAllowList` (with or without `ipStrategy.depth`) cannot distinguish a loopback client from
another LAN/tailnet client in local k3d, and a client-supplied `X-Forwarded-For` is not trustworthy.
Do not use a per-client IP middleware as a local access control; restrict at the host/port binding
instead, and accept that edge IP filters are stubbed locally (their wiring is proven by config
tests, not by a request).
