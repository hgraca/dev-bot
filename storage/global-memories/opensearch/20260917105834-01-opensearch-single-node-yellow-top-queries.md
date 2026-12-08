---
date: 2026-09-17
keywords: ["opensearch", "cluster-health", "top-queries", "healthcheck", "single-node"]
trigger-on: ["opensearch-healthcheck", "opensearch-single-node", "docker-compose-healthcheck"]
---

## OpenSearch reports `yellow` on a healthy single-node cluster — never gate a healthcheck on `green`

OpenSearch 2.x auto-creates its query-insights index (`top_queries-YYYY.MM.DD-*`) with the default 1 replica. On a single-node cluster (`discovery.type=single-node`) that replica can never be assigned, so `_cluster/health` reports `status: yellow` with `unassigned_shards: 1` and `active_shards_percent_as_number: 80.0` — even though the node is serving traffic normally and the cluster is fully usable. Other system indices (`.plugins-ml-config`, `.opensearch-observability`) are created green, so the status flips from `green` to `yellow` a short time after first boot, once the first `top_queries` index appears; a `green` reading taken immediately after startup is time-dependent, not an invariant. Consequence for container healthchecks: test HTTP 200 only — `curl -fsSL http://localhost:9200/_cluster/health` — and never tighten it to require `status: green` or parse the status field, or the container will never report healthy on a single-node setup. Verified on `opensearchproject/opensearch:2.19.0`; diagnose with `GET /_cat/indices?v&h=index,health,pri,rep`.
