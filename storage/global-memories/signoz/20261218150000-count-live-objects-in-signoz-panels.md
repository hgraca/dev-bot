---
date: 2026-12-18
keywords: ["signoz", "clickhouse-sql", "dashboard-panel", "time-series"]
aliases: ["count series per bucket inflation", "live count panel", "last_seen liveness"]
trigger-on: ["signoz-dashboard-live-count"]
---

## Counting live objects in a SigNoz metric panel

A builder `count` (or raw `latest`) over a time bucket counts every series with any sample in that bucket — including objects that died mid-bucket — so the number grows with the bucket width and stays inflated on long ranges. For a live count use a ClickHouse SQL panel: per bucket and series take `argMax(value, unix_milli)` and `max(unix_milli)/1000`, compute the bucket's last sample as `max(last_seen) OVER (PARTITION BY bucket, entity)`, then count series with `last_value = 1 AND last_seen >= bucket_last_seen - 120`. Measuring freshness against the bucket's last sample (not the wall-clock bucket end) turns a collection outage into the last known count instead of a false zero, and a bucket with no samples produces no row. Filter `signoz_metrics.distributed_samples_v4` alone on metric name and env: an INNER JOIN to `distributed_time_series_v4_1day` for fingerprint existence drops the oldest day of a 30-day range because that day table retains 30 days from each day's start. In ClickHouse SQL panels SigNoz substitutes a multi-select variable as a ClickHouse array literal (`['a','b']`), so `col IN $var` works; a single value is still an array only if the variable is multi-select, and `__all__` is substituted literally — an All selection matches nothing in a ClickHouse SQL panel, whereas builder queries drop the predicate. Keep the variable predicate as a direct `IN $var` rather than wrapping it in an OR to special-case All.
