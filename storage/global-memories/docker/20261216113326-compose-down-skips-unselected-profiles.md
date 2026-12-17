---
date: 2026-12-16
keywords: ["docker", "docker-compose", "profiles", "down", "purge"]
aliases: ["compose profile teardown", "profiled service left running"]
---

## `docker compose down` leaves services behind unselected profiles running

A service declared with `profiles: ["workers"]` is skipped by a bare `docker compose up` and also by a bare `docker compose down`: the down command stops only the unprofiled services, while the profiled containers keep running and hold the project network so its removal fails with `Resource is still in use`. Every teardown path — manual commands, Makefile `down`/`purge` targets, CI cleanup — must pass `--profile <name>` for each profile it owns to stop those containers; the same flag on `docker compose --profile <name> up -d <service>…` is the opt-in start. Verified on Compose v5.8.1.
