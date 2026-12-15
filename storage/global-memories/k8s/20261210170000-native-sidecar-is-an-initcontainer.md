---
date: 2026-12-10
keywords: ["k8s", "native-sidecar", "initContainers", "kubectl"]
aliases: ["sidecar container", "restartPolicy Always", "pod has two containers but kubectl shows one"]
trigger-on: ["k8s-native-sidecar", "kubectl-container-list"]
---

## A native sidecar is an initContainer, so `.spec.containers` hides it

A container declared under `initContainers` with `restartPolicy: Always` is a **native sidecar** (Kubernetes 1.29+): it starts before the app container and runs for the pod's whole lifetime.

`kubectl` keeps it out of `.spec.containers`, so `jsonpath={.spec.containers[*].name}`, `-o custom-columns=...:.spec.containers[*].name`, and anything else reading that field report **one fewer container than the pod actually has** — and a reader concludes a container went missing. Confirm with `-o yaml` and look at `initContainers`; a `restartPolicy: Always` there is the tell.

Two consequences: `kustomize`'s `images:` transformer and ArgoCD's digest assertions must match `(initContainers|containers)`, not just `containers`, or a pinned sidecar image goes unverified.
