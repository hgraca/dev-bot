---
date: 2026-12-16
keywords: ["docker", "docker-compose", "service-key", "labels", "per-project"]
---

## A compose service key is part of container identity across files in one project

Compose matches and owns a container by the pair `com.docker.compose.project` (the `name:` field, or `-p`) and `com.docker.compose.service` (the service key under `services:`), not by `container_name`. Two rendered compose files that share `name: X` and reuse the same service key therefore describe the same service to Compose: `docker compose -f A up` treats B's container as its own and recreates or replaces it, and `docker compose -f A down` removes B's container, even when `container_name` and published ports differ. Render a distinct service key per entity (`service-<id>`) for per-entity files that must share one Compose project; a distinct `container_name` alone does not isolate them. An orphan warning on `up` from the other files' containers is expected and harmless, and `down --remove-orphans` still collects the whole project.
