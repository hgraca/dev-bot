---
date: 2026-12-17
keywords: ["docker", "disk-usage", "prune", "images", "build-cache"]
aliases: ["docker system df reclaimable misleading", "image last used docker"]
trigger-on: ["docker-prune", "docker-disk-usage"]
---

## `docker system df` RECLAIMABLE is not safe-to-reclaim — and images carry no last-used time

`docker system df` counts every image with no container as reclaimable, but "no container references it now" is not "dead": on a dev box, 20 of 53 such images had been built in the last 3 days for worktrees that were simply down, and ~11 were multi-GB compose-stack images whose stack was not running. Docker keeps **no last-used timestamp for images** — only `Created` (when built or pulled) plus the containers that exist right now (`Created`/`State.FinishedAt`). A defensible call combines three signals: the image's `Created` date, whether a compose/Dockerfile still references the tag, and whether the worktree/project it was built from still exists; an image with `RepoDigests` is re-pullable (cheap), one without is a local build (rebuild time). Build cache is different: it _does_ record `LastUsedAt` — `docker buildx du --format json` exposes it per record and `docker builder prune --filter until=<duration>` honours it, so when every record was used within the last day a cache prune frees ~nothing. Volumes are the other trap: a large volume that becomes unattached because its stack was stopped is not reclaimable in any useful sense — check what is still running before reading the percentage.
