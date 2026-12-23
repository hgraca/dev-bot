---
date: 2026-12-23
keywords: ["signoz", "retention", "api", "cold-storage", "clickhouse"]
trigger-on: ["signoz-retention-set", "signoz-cold-storage"]
---

## SigNoz retention API: logs on v2, traces and metrics on v1

Setting retention through SigNoz's API (v0.153) takes two routes, not one. `POST /api/v2/settings/ttl` takes `{type, defaultTTLDays, ttlConditions, coldStorageVolume, coldStorageDurationDays}` and **refuses anything but logs** (HTTP 400 `custom retention TTL only supported for logs`) once the logs `_retention_days` column exists — which it does on any current install. Traces and metrics go to `POST /api/v1/settings/ttl` with everything as query parameters: `type`, `duration`, `coldStorage`, `toColdDuration`, each duration a Go duration string (`time.ParseDuration`, so `2160h`, never `90d`). With a cold-storage volume set, SigNoz rewrites each managed table's TTL to two rules — delete at the retention interval, move to the volume at the cold interval — for logs as `toIntervalDay(_retention_days) DELETE, toIntervalDay(_retention_days_cold) TO VOLUME '<vol>'` (column DEFAULTs only, so existing log rows keep their old values — a window change is new-ingest-only, and the columns sit in the partition key so it cannot be backfilled with an UPDATE), for traces/metrics as fixed `INTERVAL <seconds> SECOND` pairs.

Read-backs: `GET /api/v2/settings/ttl` returns logs in days (`default_ttl_days`, `cold_storage_ttl_days`, `ttl_conditions`); `GET /api/v1/settings/ttl?type=<signal>` returns traces/metrics in hours and its `expected_*_duration_hrs` fields are the ones to trust — the parsed `*_ttl_duration_hrs` regex only knows `toIntervalSecond(...)` and reads -1 once a cold-storage TTL is in place. The v2 logs record is replaced whole on write, `ttl_conditions` included, so read them and send them back unchanged to keep UI-authored custom rules. Cold-storage readiness is checkable before writing: `GET /api/v1/disks` lists `system.disks` as a bare JSON array — a write without the volume leaves the columns half-changed.
