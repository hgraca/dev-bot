---
date: 2026-12-24
keywords: ["docker", "buildkit", "veth", "build.network", "ERR_NETWORK_CHANGED"]
aliases: ["build network host", "custom build network rejected", "RUN step veth churn"]
trigger-on: ["docker-build-network", "dockerfile-run-network"]
---

## A Docker build cannot use a custom network name — only `network: host` avoids the per-RUN veth churn

Every BuildKit `RUN` step runs in a fresh network namespace, and attaching it to a bridge creates and then removes a host `veth` pair — netlink link events Chromium treats as a network change, aborting in-flight requests with `ERR_NETWORK_CHANGED`. The embedded `docker`-driver builder accepts only `default`, `host` and `none`: a permanent bridge network cannot even be named per build — `docker build --network <name>` fails with `network mode "<name>" not supported by buildkit - you can define a custom network for your builder using the network driver-opt in buildx create` — and even on a `docker-container` builder a bridge still gives each fresh sandbox its own `veth` pair, so the link events remain. `build.network: none` removes the churn but also all network in `RUN`, breaking composer/npm/apt. `build.network: host` is build-time only (`services.<svc>.networks` still governs the running container), but its flip side is that a `RUN` step binding a port already in use on the host fails with `EADDRINUSE` and aborts the build (exit 1); a builder created with `--driver-opt network=host` gives the same effect machine-wide without touching any file.
