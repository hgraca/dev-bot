---
date: 2026-09-17
keywords: ["docker", "docker-compose", "network-alias", "dns", "shared-network"]
trigger-on: ["docker-compose-shared-service", "docker-network-alias", "external-docker-network"]
---

## Two Compose services sharing a name on one external network make DNS resolution ambiguous

When a container joins a user-defined Docker network (including one declared `external: true`), Compose registers the service name as a network alias on that network. If two _different_ Compose projects each define a service with the same name and attach both to the same external network, the alias exists twice — e.g. hotels-api's own `opensearch` service and a shared `opensearch` service both joining `get-e-dev`. Docker's embedded DNS then returns multiple A records for that name and the client picks one nondeterministically, so an app configured with `OPENSEARCH_HOST=http://opensearch:9200` can silently reach either backend. This is the core hazard when migrating a per-project backing service into a shared compose: during the coexistence window the service name is no longer unambiguous. Check with `docker inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{$v.IPAddress}}{{end}}' <container>` (an exited container contributes no alias, so a stopped old service hides the problem). Treat removing the old per-project service as a rollout prerequisite sequenced with the shared one — a bare `docker compose up -d <service>` in the old project re-registers the stale alias with no guard, so the dangerous state is one ordinary `make up` away, not merely theoretical.
