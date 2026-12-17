---
date: 2026-12-15
keywords: ["argocd", "helm", "adoption", "application", "serviceaccount"]
aliases: ["adopt existing helm release with argocd", "chart app already synced empty history"]
trigger-on: ["argocd-chart-app-adoption"]
---

## Adopting an existing Helm release as an Argo CD chart Application

Adding a chart Application over objects installed by Helm is usually a no-op when the chart version and values match: Argo CD can report Synced immediately with an empty `status.history` and no sync operation run at all, so the objects keep their Helm labels and gain no `argocd.argoproj.io/tracking-id` (and no `argocd-controller` managedFields entry) until the first real diff or self-heal. Do not treat the missing annotation as failure; compare rendered `helm template` output with live object names/images to confirm parity. Two traps: if the chart and another Application both declare the same object (e.g. a ServiceAccount already owned by a manifest Application), set the chart's create flag to false (`serviceAccount.create: false`, `name: ...`) so one Application owns it, and pin `ServerSideApply=true` for CRD-bearing charts. Capture the release's live values first with `helm get values <release> -n <ns>` — they live in a Secret that read-only agent identities cannot list.
