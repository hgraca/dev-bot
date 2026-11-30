---
date: 2026-11-27
keywords: ["k8s", "k3d", "image", "rollout", "docker"]
trigger-on: ["k3d-image-import-same-tag", "local-image-rebuild", "imagePullPolicy-Never"]
aliases: ["new code not running in the pod", "rebuild had no effect", "stale local image"]
---

## Re-importing a k3d image under the same tag reaches no pod until something restarts it

`k3d image import <image> -c <cluster>` only writes the new layers into the
node's containerd store. It does not touch any workload, and an image tag is not
a version: if the manifest still says `image: myapp:local`, `kubectl apply` of
that manifest is a no-op (identical pod template), and the running pod keeps the
old layers forever. With `imagePullPolicy: Never` there is not even a restart
that picks the new image up by accident — the policy is what makes a local
import work at all, and also what makes the staleness silent.

The deploy step for "rebuilt source" is therefore two actions: import, then
`kubectl rollout restart deployment/<name> -n <ns>` (a pod delete works too,
since a fresh pod with `Never`/`IfNotPresent` resolves the tag against the
node's store). Symptom to recognise: the test suite still fails exactly as
before, against code you can see in the working tree — check the pod's start
time before debugging the change.
