---
date: 2026-12-08
keywords: ["signoz", "service.name", "k8sattributes", "otel"]
aliases: ["empty service name", "OTEL_SERVICE_NAME label", "unattributed pods"]
---

## For kubelet/container metrics, `service.name` comes from the pod label `OTEL_SERVICE_NAME`

The k8sattributes processor in the signoz-k8s-infra collector carries `- tag_name: service.name` / `key: OTEL_SERVICE_NAME` / `from: pod`, so a pod-template label is what attributes `container.cpu.usage` and `container.memory.working_set` to a service. No env var and no image change are needed for the metrics; the SDK env matters only for the app's own traces. This matters because anything that filters `service.name EXISTS` — every budget alert here — silently skips pods without the label, and `kubectl` shows nothing wrong. A quick detector: query `container.cpu.usage` grouped by `service.name` with `service.name NOT EXISTS`; the empty group lists every unattributed workload. Workloads created before the label convention (older Deployments, CronJobs, one-off Jobs) are the usual offenders, and a CronJob's own label patch may target `kind: Deployment` only.
