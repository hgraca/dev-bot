---
date: 2026-12-03
keywords: ["k8s", "aws-cni", "pending", "rollout"]
aliases: ["failed to assign an IP address", "FailedCreatePodSandBox"]
---

## AWS CNI IP exhaustion surfaces as pods stuck Pending during rollouts

A rollout that surges pods can outrun the node's available ENI/IP capacity. The kubelet reports `FailedCreatePodSandBox ... plugin type="aws-cni" ... failed to assign an IP address to container`, the pod stays `Pending` (or briefly `ContainerCreating`), and — importantly — **it retries on its own**, so a single look at `kubectl get pods` during the surge is misleading. ArgoCD then reports the app as `Progressing` and names the workload it is waiting on, which looks like a broken deployment rather than an infrastructure capacity limit. Diagnose with `kubectl get events --field-selector involvedObject.name=<pod>` and look for `FailedCreatePodSandBox`; confirm recovery by re-reading the pod a minute later. If it recurs on every rollout, treat it as node IP/pod-density capacity (or surge policy) and fix it there — not by re-running the release. In the GET-E prod cluster this appeared on zendesk-synchronizer, flight-service and core rollouts on the same day, and every one self-healed.
