---
date: 2026-12-15
keywords: ["k8s", "k3d", "coredns", "dns", "resolv.conf"]
aliases: ["k3d dns timeout", "coredns server misbehaving"]
---

## k3d node DNS goes stale after a host resolver change; CoreDNS pods then time out

When the host's network/DNS changes after a k3d cluster was created, the node container's `/etc/resolv.conf` can still list dead upstreams (or `198.18.0.1`, the docker gateway resolver, which takes seconds cycling dead resolvers). Pods resolve through CoreDNS, whose `forward . /etc/resolv.conf` then exceeds its timeout and logs `i/o timeout`; in-cluster names work but external lookups (Helm chart pulls, plugin downloads, CAPI calls) fail. Diagnose by comparing `docker exec <node> nslookup <name> <server>` against a direct working resolver. Fix locally by writing `nameserver 8.8.8.8` into the node container's `/etc/resolv.conf` and restarting CoreDNS (its pod copies the node file at creation, so a rollout is required).
