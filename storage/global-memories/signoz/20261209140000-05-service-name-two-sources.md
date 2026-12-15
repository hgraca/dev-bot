---
date: 2026-12-09
keywords: ["signoz", "service-name", "otel", "k8sattributes", "labels"]
aliases: ["rename a service in signoz", "service.name from pod label", "alerts keyed on wrong service"]
trigger-on: ["signoz-service-name", "otel-service-rename"]
---

## `service.name` has two independent sources — renaming needs both

Splitting one workload into its own service requires changing two things, because metrics and traces/logs do not read the same place:

- **Metrics** get `service.name` from the pod label `OTEL_SERVICE_NAME`, extracted by the collector's `k8sattributes` processor.
- **Traces and logs** carry the resource attribute the OTel SDK builds from the container's `OTEL_SERVICE_NAME` **environment variable**.

Changing only the pod label produces a service that exists in metrics and nowhere else. An explicit `env` entry on the sidecar outranks an `envFrom` configMap reference, so it can override the shared value without editing the shared configMap — but the container then disagrees with the pod label unless the label is changed too.

Verify by listing the metric service names after the rollout: the new name should appear, and the old name should have lost that workload's series. Dashedboards and alert rules keyed on the old name silently stop covering it.
