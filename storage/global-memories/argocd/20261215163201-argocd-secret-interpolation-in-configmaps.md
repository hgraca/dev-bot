---
date: 2026-12-15
keywords: ["argocd", "dex", "clientsecret", "configmap", "secret"]
aliases: ["$argocd-dex-secret:dex.github.clientSecret", "argocd dex config secret reference"]
trigger-on: ["argocd-dex-client-secret-reference"]
---

## Argo CD resolves `$<secret>:<key>` references in ConfigMap values

Argo CD expands values in its own ConfigMaps that start with `$`: `$key` looks in `argocd-secret`, and `$<secret-name>:<key>` reads `data.<key>` from another Kubernetes Secret — which must carry the label `app.kubernetes.io/part-of: argocd` or the lookup fails with "config referenced '...', but key does not exist in secret". This lets `argocd-cm` be committed to git with `dex.config` `clientSecret: $<secret>:dex.github.clientSecret` instead of a plaintext OAuth secret, storing the value in a dedicated Secret (e.g. `argocd-dex-secret`) created out of band. Ordering matters: create the Secret before the ConfigMap syncs with the reference, or SSO login breaks until it exists.
