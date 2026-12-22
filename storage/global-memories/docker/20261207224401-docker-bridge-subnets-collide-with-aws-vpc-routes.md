---
date: 2026-12-07
keywords: ["docker", "default-address-pools", "vpc", "vpn", "routing"]
aliases: ["docker bridge hijacks AWS route", "no route to host 113", "default bridge subnet collision", "ElastiCache unroutable"]
superseded_by: ["docker/20261222125913-docker-address-pools-vs-vpn-routes-and-tailscale.md"]
---

## Docker user-network subnets collide with AWS-VPC / VPN routes

> **Superseded by** `docker/20261222125913-docker-address-pools-vs-vpn-routes-and-tailscale.md` (2026-12-22) — the CGNAT `100.64.0.0/16` pool recommendation no longer holds alongside Tailscale.

Docker allocates user-network bridges from the RFC1918 `172.16.0.0/12` block (docker0 is 172.17.0.0/16). A network created there that matches a subnet routed by a VPN — or an AWS VPC pod/ElastiCache range such as 172.29/172.30/172.31 — installs a connected `/16` route that wins over the VPN's, so packets to the private endpoint go into the local `br-*` bridge and fail with `No route to host (errno 113)`. Fix: set `default-address-pools` in `/etc/docker/daemon.json` to a whitelist outside every routed range (CGNAT `100.64.0.0/16` + `100.65.0.0/16`, size 24, is safe), restart docker, then recreate every existing network — the setting governs only NEW networks, so pre-existing `br-*` bridges on 172.x persist until their stack is `down`/`up` or pruned. Note `dockerd --validate --config-file=...` prints its verdict on **stderr** and exits 0; capture `2>&1` or trust the exit code, or a passing config reads as a failure and rolls back.
