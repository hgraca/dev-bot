---
date: 2026-11-29
keywords: ["k8s", "k3d", "image", "cronjob"]
---

## `make apply` does not rebuild a local image, and nothing restarts for a changed tag

In a k3d setup whose manifests pin `imagePullPolicy: Never` with a stable tag, the manifests describe
*which* image to run, not *what is in it*: an apply installs a changed Deployment/CronJob spec but
keeps running the image already imported into the node. `make apply APP=x` therefore never picks up a
changed Dockerfile or script — only the project's image-build step (`build-image.sh` → `docker build`
→ `k3d image import`) does, and `make up` is often the only caller of it.

Consequences worth knowing: a CronJob keeps executing the old image until it is rebuilt *and* a later
pod is scheduled; a Deployment with a stable tag needs an explicit `rollout restart` after the import;
and a verification run can "pass" against code that was never loaded. Check the image ID
(`docker image inspect`, or the pod's `imageID`) against the build you expect, and rebuild + restart
when proving a behaviour change in a local-image cluster.
