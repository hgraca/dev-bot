---
date: 2026-12-03
keywords: ["argocd", "sync-wave", "consumer", "dependency"]
aliases: ["sync wave deadlock", "wave ordering first sync"]
trigger-on: ["argocd-sync-wave"]
---

## A waved workload needs its dependencies in an earlier wave

Argo applies a wave, waits for it to become healthy, then applies the next. A consumer moved to `-2` therefore deadlocks a *first* sync of a new Application copy when anything it references still sits at wave `0`: the pod cannot start (`serviceAccountName` rejected, `envFrom` ConfigMap/ExternalSecret missing, a StatefulSet's governing headless Service absent), so the wave never becomes healthy, and the wave that would create those objects is never applied. Existing clusters never show it because the objects already exist, which is why it passes review and staging.

Before waving a workload, wave everything it references — ServiceAccount, generated ConfigMaps, ExternalSecrets, the headless Service — into an earlier wave (`-4` in our repos), keep `Sync`-hook migrations one step before the consumers (`-3`), and leave producers at `0`. A `PreSync` hook already runs before the whole Sync phase, so only `Sync` hooks need a wave of their own. Generating the ConfigMap is not enough: `configMapGenerator` output is a plain wave-0 resource and inherits the deadlock.
