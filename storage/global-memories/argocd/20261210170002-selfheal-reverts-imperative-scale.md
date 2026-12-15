---
date: 2026-12-10
keywords: ["argocd", "selfHeal", "gitops", "replicas"]
aliases: ["scale to zero reverts", "kubectl scale undone", "manifest is the switch"]
trigger-on: ["argocd-selfheal", "gitops-scale-down"]
---

## With selfHeal on, an imperative scale-down lasts one sync

Scaling a Deployment from an ArgoCD-managed application with `kubectl scale` (or `kubectl patch … spec.replicas`) appears to work, then reverts: the controller reconciles live state back to the manifest's replica count, recreating pods. The window is one sync interval, so it can look successful for minutes.

To stop something for real, change what Git says — set `resources: []` in the `kustomization.yaml` (or the replica count there), not the cluster. `selfHeal: false` is the alternative, but that is an Application-policy change and disables drift correction for everything else it manages.

Deleting the objects is likewise not enough: with `prune: true` they are removed by the sync, and without it they linger. `resources: []` plus prune is the combination that both stops the pods and keeps Git and the cluster honest.
