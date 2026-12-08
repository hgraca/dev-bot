---
date: 2026-12-07
keywords: ["docker", "buildkit", "compose", "make"]
aliases: ["registry cache importer", "pull access denied", "make up fails but make app works"]
trigger-on: ["buildkit-registry-cache", "compose-up-build"]
---

## `failed to configure registry cache importer: pull access denied` breaks the image build, not the running container

A compose stack whose `make up` builds with `--cache-to type=registry` (and a matching `cache-from`) fails at build time with `failed to configure registry cache importer: pull access denied, repository does not exist or may require authorization` whenever the local Docker daemon is not authenticated to that registry — the cache export is an auth'd push, so the whole build aborts before any layer runs. The already-built image is unaffected, so `make app`, `docker compose run` and `exec`-style targets keep working and the failure looks like a broken code change when nothing is wrong with the code. Fix the environment (`docker login <registry>`) or drop the `cache-from`/`cache-to` flags for a local build; never treat it as a symptom of the change under test.
