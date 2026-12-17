---
date: 2026-12-17
keywords: ["k8s", "external-secrets", "eso", "reloader", "secrets-manager"]
aliases: ["refreshPolicy OnChange", "ExternalSecret rotation never syncs"]
trigger-on: ["eso-refresh-policy", "external-secret-rotation"]
---

## External Secrets `refreshPolicy: OnChange` never re-reads the secret store on rotation

In External Secrets Operator, `spec.refreshPolicy: OnChange` does **not** mean "sync when the remote secret changes" — the CRD defines it as syncing only when the ExternalSecret's own metadata or spec changes. With it, a rotation or revocation performed in the secret store is never re-read: the Kubernetes `Secret` keeps the old value until someone edits the ExternalSecret (or forces a sync), so the new credential never reaches the workload. A Secret-driven reloader (e.g. stakater/reloader) does not close the gap — it only watches Kubernetes `Secret`/`ConfigMap` change events and has no access to the external store, so with OnChange the first link of the chain never fires and nothing rolls the pods. Use the default `Periodic` policy with an explicit `refreshInterval` (e.g. `5m`): polling cost is negligible, and a changed `Secret` then triggers the reloader rollout on its own. An absent `refreshPolicy` defaults to Periodic; check the field per resource to find the OnChange outliers.
