---
date: 2026-12-20
keywords: ["k8s", "k3d", "cluster-edit", "port-add", "loadbalancer"]
aliases: ["k3d cluster edit leaves serverlb stopped", "duplicate port-add error"]
trigger-on: ["k3d-cluster-edit-port", "k3d-port-backfill"]
---

## k3d cluster edit --port-add on an existing mapping replaces the load balancer and can leave it stopped

`k3d cluster edit <cluster> --port-add 1.2.3.4:80:80@loadbalancer` does not check whether the
mapping exists: it renames and stops the current `k3d-<cluster>-serverlb`, creates a new one, and
only then fails to bind with `address already in use`. The rollback can leave the serverlb `Exited`,
taking every ingress route down until `k3d cluster start <cluster>` restarts it. A backfill step
that repeats an add with `|| true` therefore bounces — and can break — ingress on every run. Check
`docker port k3d-<cluster>-serverlb` for the mapping first and skip the edit when it is already
published; never suppress the edit's stderr with `|| true` unless only the documented duplicate
case is to be tolerated.
