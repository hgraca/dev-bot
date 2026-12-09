---
date: 2026-12-08
keywords: ["k8s", "eks", "prefix-delegation", "max-pods", "vpc-cni"]
---

## EKS prefix delegation does not raise max-pods on existing or churn-replaced nodes

Enabling `ENABLE_PREFIX_DELEGATION=true` on the `vpc-cni` add-on makes new pods draw IPs from `/28` prefixes, but kubelet `max-pods` is fixed at node launch: for managed node groups it is computed and injected into the bootstrap only when the group is **created or its AMI updated**, so a scale-out or ordinary instance replacement inside the same group keeps the old value (`r7i.xlarge` stays `58`, not `110`). To actually raise the ceiling you must run `aws eks update-nodegroup-version` (or create a new group) — then new nodes bootstrap at ~`110` (EKS caps at 110 for <30 vCPU). Separately, `aws eks update-addon --configuration-values` **replaces the entire config**, so pass every key you want to keep (e.g. the existing `env` entries) or they reset to defaults; `--resolve-conflicts OVERWRITE` applies the supplied config deterministically. Verify with `kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name} {.status.capacity.pods}{"\n"}{end}'`. Staging can already be at 110 (prefix enabled long ago) while prod sits at 58 — the difference is node bootstrap, not the DS env.
