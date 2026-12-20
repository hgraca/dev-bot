---
date: 2026-12-20
keywords: ["signoz", "clickhouse", "distributed_time_series_v4_1day", "shards"]
aliases: ["local metadata table", "time_series_v4_1day", "distributed metadata table"]
---

## Metric SQL joins the distributed metadata table, not the local one

A metrics query joins samples (`signoz_metrics.distributed_samples_v4`) with series metadata;
use the **distributed** metadata table (`signoz_metrics.distributed_time_series_v4_1day`) so
every shard's series are discovered. The local `signoz_metrics.time_series_v4_1day` works on a
single-shard instance and silently misses series on other shards when clustered. Run label and
environment lookups, including dashboard variable queries, on the distributed table too.
