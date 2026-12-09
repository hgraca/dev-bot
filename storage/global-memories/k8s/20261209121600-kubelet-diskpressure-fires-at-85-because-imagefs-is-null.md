---
date: 2026-12-09
keywords: ["k8s", "kubelet", "diskpressure", "imagefs", "eviction"]
aliases: ["node pressure eviction", "imagefs.available", "stats summary", "configz"]
trigger-on: ["kubelet-disk-eviction", "node-disk-pressure"]
---

## A Bottlerocket/EKS kubelet evicts at 85% used, and the crossing is usually a sub-minute burst

`stats/summary` on a Bottlerocket EKS node reports `node.imageFs: null`, so nodefs and imagefs are the same data volume and the tighter of the two hard thresholds binds: `evictionHard.imagefs.available: 15%` — eviction at 85% used, not the 90% that `nodefs.available: 10%` suggests. Reading the filesystem every 60 seconds therefore misses the event: a node sits at 76-82% for minutes, crosses 85% for seconds while container images are pulled during a deploy, evicts, and is back to 76% at the next scrape, leaving an 80%-looking scene that no threshold explains. Treat image-pull bursts of 1-3 GB per minute as normal when sizing headroom. Diagnose with `kubectl get --raw /api/v1/nodes/<node>/proxy/stats/summary` (read the `node.fs` / `node.imageFs` pair) and `.../proxy/configz` (read `evictionHard`, `imageGC*ThresholdPercent`, `kubeReserved`). Those two reads need `nodes/proxy`, which is the whole kubelet API including exec and logs, so hand them to a human with cluster admin or to a throwaway ServiceAccount rather than widening an agent role; sample the filesystem at 10-15 s if the crossing itself must be provable.
