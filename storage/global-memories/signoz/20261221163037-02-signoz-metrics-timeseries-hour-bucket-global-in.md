---
date: 2026-12-21
keywords: ["signoz", "clickhouse", "metrics", "distributed", "global-in"]
aliases: ["time_series_v4 bucketed hourly", "distributed join GLOBAL IN", "series table granularity"]
---

## SigNoz metrics series table is hour-bucketed; join distributed tables with GLOBAL IN

`signoz_metrics.distributed_time_series_v4` stores `unix_milli` as the start of the bucket and is hour-bucketed (24 distinct buckets across 24 h) — only the `_1day` sibling is day-bucketed. A metadata lookback of `unix_milli >= now - 3600000` therefore always covers the current hour's bucket for a fingerprint lookup, while a 24 h lookback scans roughly 8x more bytes for no correctness gain; at an exact hour boundary the previous hour's bucket is still in the trailing hour. Both `distributed_samples_v4` and `distributed_time_series_v4` are DISTRIBUTED and share the shard key `cityHash64(env, temporality, metric_name, fingerprint)`: join them with `fingerprint GLOBAL IN (SELECT fingerprint FROM distributed_time_series_v4 WHERE ...)` (or a GLOBAL join) rather than a plain join of two distributed tables, and add the `env IN $environment` predicate to the metadata subquery too — `env` leads the sort key, so it prunes granules. In SigNoz ClickHouse SQL `$variable` (e.g. `$environment`) is a supported dashboard-variable interpolation and formats a list as an array for `IN`; `{{.variable}}` also works. An inner aggregate such as `count()` returns 0 rather than an empty result, which keeps scalar panels off "No Data".
