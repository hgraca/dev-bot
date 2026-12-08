---
date: 2026-11-09
keywords: ["docker", "host.docker.internal", "docker-desktop", "extra_hosts", "dns"]
aliases: ["host-gateway", "NXDOMAIN", "container cannot reach host"]
trigger-on: ["docker-host-gateway", "macos-docker-desktop"]
---

## Docker Desktop's host.docker.internal dies behind a VPN resolver — pin it, and it does reach loopback

Docker Desktop normally resolves `host.docker.internal` through its embedded DNS, but when the host's resolver is a VPN server that lookup is forwarded there and answers NXDOMAIN, so every container dial fails with `lookup host.docker.internal on <vpn-ip>:53: no such host`. An `/etc/hosts` pin bypasses DNS entirely: `docker run --add-host host.docker.internal:host-gateway …` or compose `extra_hosts: ["host.docker.internal:host-gateway"]`. On macOS Desktop (verified on 29.5.3 arm64) the entry resolves to 192.168.65.254, and Desktop proxies that address to the host's loopback — so a database published only on `127.0.0.1:3306` is reachable. Linux is different: there host-gateway is the bridge address and a 127.0.0.1-bound service stays unreachable, which is why Linux keeps `network_mode: host`. Verify with a real client handshake, never `docker ps`: `docker run --rm --add-host host.docker.internal:host-gateway redis:7-alpine redis-cli -h host.docker.internal ping` → PONG.
