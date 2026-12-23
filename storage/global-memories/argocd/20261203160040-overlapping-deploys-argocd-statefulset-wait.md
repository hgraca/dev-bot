---
date: 2026-12-03
keywords: ["argocd", "statefulset", "rollout", "gitops"]
aliases: ["waiting for healthy state of StatefulSet", "currentRevision updateRevision"]
---

## Overlapping deploys leave ArgoCD waiting on a StatefulSet and old pods looking Failed

When two merges land minutes apart, the second pin supersedes the first while its rollout is still running. Two symptoms look like a broken release but are not: old-ReplicaSet pods show `Failed` because the deployment controller SIGTERMs them (exit code 143) mid-rollout, and ArgoCD sits in `Progressing` with `waiting for healthy state of apps/StatefulSet/<name>` because the StatefulSet's `status.currentRevision` and `status.updateRevision` still differ while its single pod is being replaced. Read the pod's `deletionTimestamp` (a terminating pod still reports `Running`) and compare each workload's `<ORG>.io/commit-sha` label and pod `startTime` against the newest GitOps pin; the app's operation message alone cannot tell "the new release is broken" from "a newer release is still rolling". Wait for convergence — in this estate both rollouts carried the same code change, and the cluster settled on the newer one with 0 restarts. If the STS revisions do not converge, inspect the statefulset spec image against the running pod's image rather than trusting either.
