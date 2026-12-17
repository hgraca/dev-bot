---
date: 2026-12-15
keywords: ["argocd", "crd", "tracking-id", "drift", "prune"]
aliases: ["argocd.argoproj.io/tracking-id missing on CRDs", "CRDs have no tracking annotation"]
trigger-on: ["argocd-crd-tracking-id"]
---

## Argo CD never stamps the tracking-id annotation on CRDs

Argo CD v3.6.1 deliberately skips tracking annotations for CustomResourceDefinitions: `Normalize` in `util/argo/resource_tracking.go` returns early when `kubeutil.IsCRD(live)` ("CRDs don't get tracking annotations"), and the compare path only injects the annotation when it rewrites a resource's namespace, so cluster-scoped CRDs never receive `argocd.argoproj.io/tracking-id`. Upstream issue argoproj/argo-cd#17400 is open (PR #27600 proposes preserving it) after #22721/#22722 stopped normalising tracking on live CRDs. Consequence: CRDs shipped by an Application (chart or upstream manifest) appear in `status.resources` as Synced, and drift on declared CRDs is still detected and self-healed — `isSelfReferencedObj` builds the expected identity from the desired manifest, not the live annotation — but annotation-based ownership bookkeeping and pruning of an extraneous CRD do not work, and the orphan view can list them as unowned. Do not hand-annotate as a workaround (the docs mark manual tracking annotations unsupported); note the gap and rely on `prune: false` for CRD Applications.
