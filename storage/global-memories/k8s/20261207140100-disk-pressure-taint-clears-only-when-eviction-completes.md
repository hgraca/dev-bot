---
date: 2026-12-07
keywords: ["k8s", "disk-pressure", "eviction", "taint", "OOMKilled"]
aliases: ["NoSchedule disk-pressure", "pods never schedule after disk full"]
trigger-on: ["kubelet-eviction", "disk-pressure-taint"]
---

## A disk-pressure taint outlives the free space when kubelet cannot kill the evicted pods

When a node fills, kubelet evicts and applies `node.kubernetes.io/disk-pressure:NoSchedule`. After the space comes back, the taint can persist far past `evictionPressureTransitionPeriod` (5m) because the eviction loop keeps retrying pods it **cannot** kill — `ContainerStatusUnknown` entries whose sandbox is gone. Each failed attempt refreshes the condition, so nothing schedules and everything new sits `Pending`. Freeing disk is necessary but not sufficient: delete the dead pods (`Evicted`, `Completed`, `ContainerStatusUnknown`) by name, then the condition flips and pending pods schedule within seconds. On k3d the thresholds live in the node container's `/var/lib/rancher/k3s/agent/etc/kubelet.conf.d/` (`evictionHard` 5%, `evictionMinimumReclaim` 10%) — read them there before concluding the taint is stale; below the hard threshold it is genuine.
