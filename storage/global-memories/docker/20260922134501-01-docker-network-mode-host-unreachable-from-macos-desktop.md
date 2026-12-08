---
date: 2026-09-22
keywords: ["docker", "host-networking", "macos", "devbot"]
trigger-on: ["docker-network-mode-host", "macos-docker-desktop"]
---

## `network_mode: host` is unreachable from macOS Docker Desktop — the host loopback is not mapped

A container that sets `network_mode: host` on Docker Desktop for macOS shares the **Docker VM's** network namespace, not the macOS host's, so it never binds the host's `127.0.0.1`: `curl http://127.0.0.1:<port>` returns `000` and `lsof -iTCP -sTCP:LISTEN` shows no listener, even while `docker ps` shows the container `Up` and its log says "Server ready to serve!" — the classic "up but useless" gateway failure mode. Host networking is a Linux-only capability (same limitation on Windows Docker Desktop). Fix on macOS/Windows with `extra_hosts: ["host.docker.internal:host-gateway"]` plus a published port instead of `network_mode: host`, or run the server on the bridge and map the port. Diagnose with `docker inspect --format '{{.HostConfig.NetworkMode}}'` plus the host-side `curl`/`lsof` check — never infer reachability from `docker ps` alone.
