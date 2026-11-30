---
date: 2026-11-27
keywords: ["k8s", "k3d", "freshness-signal", "sentinel-file", "make-up"]
aliases: ["bootstrap marker file", "has the cluster been seeded", "empty cluster detection"]
---

## Prefer the cluster's own state over a host-side marker to decide whether to bootstrap

A `make up` that must optionally bootstrap a fresh cluster has two candidate signals: a sentinel file on the host (`storage/.bootstrapped`) or a query against the cluster. The sentinel file looks simpler and is immune to API hiccups, but it lies in the case that actually happens: `purge` removes the cluster and the file together, while a cluster deleted another way — `k3d cluster delete`, a pruned container, a rebuilt machine — leaves the file behind next to an empty cluster, and `make up` then reports success over nothing. Observed directly: a checkout with no k3d cluster still held `storage/` data from two weeks earlier. Read the cluster instead, and read the resource that covers everything the stack creates — pods, not deployments, because a StatefulSet-only half-apply counts zero deployments. Capture the probe's stdout into a variable and abort on a non-zero exit rather than piping it into `wc -l`, which reports 0 for both "empty namespace" and "kubectl failed".
