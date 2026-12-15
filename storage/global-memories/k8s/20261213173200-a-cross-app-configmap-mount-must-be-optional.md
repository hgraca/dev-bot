---
date: 2026-12-13
keywords: ["k8s", "configmap", "optional", "volume", "apply-order"]
aliases: ["CreateContainerConfigError", "missing configmap volume", "partial apply"]
trigger-on: ["k8s-configmap-volume", "k8s-apply-order"]
---

## A workload that mounts another app's ConfigMap needs the volume marked optional, or a partial apply leaves no pod

When each application ships its own manifests and a controller applies them in some order, a Deployment that mounts a ConfigMap published by a **different** app is a hidden ordering dependency: apply that one app alone (a per-app target, a redeploy of the consumer) and the pod stays in `CreateContainerConfigError` until someone applies the other app, which reads as the consumer being broken rather than never configured. The fix is to be explicit about which half owns the lifecycle: set `optional: true` on the ConfigMap volume so the pod **starts**, and make the consuming process check at use time and refuse the one operation that needs the data with a clear message of its own (e.g. `503 the policy is not published yet`) rather than dying at mount. Ordering can be relied on for the full apply — a complete pass publishes the producer first — but never for a partial one, and a workload that cannot start at all is much harder to diagnose than one that starts and says what is missing.
