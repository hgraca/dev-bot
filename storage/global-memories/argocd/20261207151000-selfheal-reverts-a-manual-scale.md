---
date: 2026-12-07
keywords: ["argocd", "selfheal", "replicas", "statefulset", "status"]
---

## Scaling an Argo-managed workload by hand is reverted within seconds

With `syncPolicy.automated.selfHeal: true`, `kubectl scale sts <name> --replicas=0` is drift from Git and the controller restores the count on its next reconcile — typically seconds. Worse, the replacement pod can land in that gap and re-create anything the scale-down was meant to free: on `k8s-<ORG>-dev` a hand-scaled `mongodb` StatefulSet came straight back and its `volumeClaimTemplates` PVC was re-provisioned, so a claim that had just been deleted reappeared bound to a fresh volume. Any procedure needing a workload at zero (claim swap, volume migration, restore) must change `replicas` **in Git**, let the sync land, and only then act — then revert the count in a second commit. Verify with `kubectl get sts <name> -o jsonpath='{.spec.replicas}'` and an empty pod list before touching the claim.
