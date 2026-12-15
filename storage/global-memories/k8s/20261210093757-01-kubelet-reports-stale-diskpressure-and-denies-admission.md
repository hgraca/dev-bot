---
date: 2026-12-10
keywords: ["k8s", "disk-pressure", "kubelet", "eviction", "admission"]
aliases: ["DiskPressure stays true after freeing space", "pod admission denied Evicted"]
trigger-on: ["kubelet-eviction", "disk-pressure-taint"]
---

## A kubelet can keep reporting DiskPressure from a reading taken before the disk was freed

After enough space is cleared, a kubelet can go on reporting `DiskPressure=True` using the pre-cleanup figure — 95% used while `df` inside the node container says 81% — leaving `node.kubernetes.io/disk-pressure:NoSchedule` in place and denying new pods at admission with `Pod admission denied … reason="Evicted"`. Two signals separate this from a genuinely stale taint: the container's own `df` disagrees with the condition, and kubelet logs show no eviction attempts after the space returned. Waiting does not clear it, and deleting evicted pods does not help — there is nothing left kubelet is permitted to evict, so its ranking loop just re-confirms the condition from the stale measurement. Restarting the k3d node containers (`k3d cluster stop` then `start`, or `docker restart` of the node containers) makes each kubelet re-measure at boot, and the condition and taint fall away within seconds. Anything pinned to those nodes by a local-path PV stays `Pending` until then, which is why a full stack can look permanently down after the disk was already fixed.
