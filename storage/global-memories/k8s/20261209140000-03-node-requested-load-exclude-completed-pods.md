---
date: 2026-12-09
keywords: ["k8s", "capacity", "requests", "node-utilization", "initcontainers"]
aliases: ["node looks 100% full", "my node math is wrong", "succeeded pods count"]
trigger-on: ["node-requested-cpu", "capacity-planning-kubernetes"]
---

## Per-node requested load: exclude completed pods, and take max(containers, init) per pod

Two arithmetic errors make a cluster look far more loaded than it is, and both are easy to make when summing requests from `kubectl get pods`:

1. **Completed pods.** `Succeeded` and `Failed` pods remain in the API (KEDA and CronJobs keep history) and still list their requests, but they hold no allocation. Counting them inflated one node to a reported 128% of allocatable; excluding the 29 completed pods across the cluster moved the real figure from 61.6% to 40.5%.
2. **Init containers.** A pod reserves `max(sum(regular containers), max(init containers))`, never the sum of both. Summing `containers` and `initContainers` together overstates any pod with a heavy init container.

Consequence: a "hot node" diagnosis built on either mistake sends you rebalancing a problem that does not exist. Verify with `kubectl describe node` (its "Allocated resources" already applies the correct formula) before acting on a computed figure. Note also that a sidecar is an `initContainer` with `restartPolicy: Always` and _does_ count in the regular sum.
