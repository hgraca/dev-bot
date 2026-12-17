---
date: 2026-12-17
keywords: ["k8s", "runAsNonRoot", "securityContext", "pod-security"]
aliases: ["container has runAsNonRoot and image has non-numeric user", "CreateContainerConfigError named USER"]
---

## `runAsNonRoot` rejects an image whose USER is a name, not a uid

A Deployment with pod-level `runAsNonRoot: true` over an image whose `USER` is a symbolic
account (e.g. `tomcat`) stays in `CreateContainerConfigError` with `Error: container has
runAsNonRoot and image has non-numeric user (...), cannot verify user is non-root`. Kubelet
cannot resolve a name at admission; it only accepts a numeric uid. Pin `runAsUser` and
`runAsGroup` (and `fsGroup` when a volume needs it) to the image's numeric ids — read them
with `docker run --rm --entrypoint id <image>` or `/etc/passwd` in the image — which also
keeps the pod admitted under restricted pod-security labels.
