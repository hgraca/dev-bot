---
date: 2026-12-04
keywords: ["docker", "compose-labels", "volume", "worktree"]
aliases: ["compose project label", "which worktree owns this volume", "docker ps Mounts json"]
trigger-on: ["compose-label-ownership", "docker-volume-ownership"]
---

## Compose labels prove the project, never the checkout — and `ps --format` mangles `.Mounts`

Containers Compose started carry `com.docker.compose.project` **and** `com.docker.compose.project.working_dir` (the directory compose ran in — in a worktree that is `<worktree>/.docker`, not the worktree root). Volumes and networks carry the project label only: no working_dir, no path. A project name is derived from the directory name (`<worktree-dir>-<main-dir>` in a worktree-scoped Makefile), so it cannot prove that a volume belongs to _this_ checkout: two checkouts can share the name, and a stopped sibling leaves nothing to tell its data from yours.

Two consequences for a teardown. **Capture ownership before the containers stop**, from what they are attached to — `docker inspect --format '{{range .Mounts}}{{.Name}} {{end}}'` and `... .NetworkSettings.Networks ...` — and keep and report anything wearing the project label that no container of this checkout used. And **`docker ps --format '{{json .Mounts}}'` is not the inspect array**: it renders a comma-joined, ellipsis-truncated string (`"/home/…,/home/…"`), so a grep for `"Name":"x"` never matches and a "is this volume still mounted" guard silently answers no. Ask with the server-side filter instead, `docker ps -aq --filter volume=<name>`, which lists running and stopped containers that mount it — and treat its failure as "unknown" and keep the volume, never as "not mounted".
