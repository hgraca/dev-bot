---
date: 2026-12-07
keywords: ["signoz", "clickhouse-sql", "metric-alert", "unix_milli"]
aliases: ["metric alert clickhouse query", "start_timestamp seconds", "gauge carry-forward"]
trigger-on: ["signoz-metric-alert-sql"]
---

## A SigNoz metric alert written as ClickHouse SQL needs its own window arithmetic

Writing a metric alert with `queryType: clickhouse_sql` bypasses the metric builder, and three of the builder's behaviours go with it. `$start_timestamp` and `$end_timestamp` are Unix **seconds** (verified live 2026-12-07), so comparing them with `unix_milli` without `* 1000` silently matches far too much or too little. There is no gauge carry-forward: the builder repeats a series' last value across empty buckets, raw SQL does not, so the sample lookback must comfortably exceed the collection cadence or the alert clears while the condition still holds. And the series-metadata table buckets `unix_milli` by hour or day, so labels must be resolved over at least 24h while only the samples are filtered to the tight window — read samples first, then join labels, never the reverse.
