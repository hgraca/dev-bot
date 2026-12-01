---
date: 2026-11-30
keywords: ["docker", "base image", "compose", "runtime currency"]
aliases: ["base image bump", "image pin sweep"]
trigger-on: ["dockerfile-base-image-bump", "docker-compose-image-pin"]
---

## A base-image bump must sweep compose files, not just the Dockerfile

Bumping `FROM image:old` to `image:new` in a Dockerfile leaves every local/dev consumer pinned to the
old tag. `docker compose` files routinely hard-code the same image (a dev frontend sidecar, a worker
runner, a database mirror) precisely so local runs match production — which means the bump's whole
point (leaving the vulnerable version) is defeated for anyone running locally.

Sweep before committing: grep the repo for the image name across `*.yml`/`*.yaml`/`Makefile*`, not
just `Dockerfile*`. Pin floaters (`image:name` with no version, or `:latest`/`:mainline`) at the same
time — a floating tag is the same class of problem in reverse, drifting per build and making CI and
local disagree. When a code reviewer flags it on one repo, treat it as a signal to check the sibling
repos: the same copy-pasted compose block is usually present in several.
