---
date: 2026-12-10
keywords: ["k8s", "k3d", "docker-logs", "timezone", "kubelet"]
aliases: ["docker logs --since returns nothing", "node container logs are UTC"]
trigger-on: ["k3d-node-debugging", "docker-logs-since"]
---

## k3d node container logs are UTC, so `docker logs --since` matches nothing on a host in local time

`docker logs --since 5m k3d-<cluster>-server-0` returns nothing while the kubelet is logging every ten seconds, because the container writes UTC timestamps and the filter is resolved against the host clock — on a CET host the two are an hour apart, so a five-minute window falls entirely outside the log. The failure is indistinguishable from a dead or wedged kubelet, and it misleads exactly when you are already debugging a stuck node. Read with `--tail N` instead of `--since` while diagnosing, and confirm the offset by comparing `date` on the host with `docker exec <node> date -u` before concluding anything from an empty window.
