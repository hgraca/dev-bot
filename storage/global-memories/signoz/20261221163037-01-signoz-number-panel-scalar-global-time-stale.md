---
date: 2026-12-21
keywords: ["signoz", "dashboard", "numberpanel", "clickhouse-sql", "reduce"]
aliases: ["scalar panel shows historical value", "number panel current value", "global_time stale bucket"]
---

## SigNoz number panel scalar over global time shows the last step, not now

A NumberPanel whose BuilderQuery scalar uses `visualization.timePreference: global_time` inherits the dashboard time range. SigNoz picks roughly `range / 288` steps, so a 30-day range runs 9000 s (2.5 h) steps, and `timeAggregation: latest` + `reduceTo: last` returns the last step's value — a bucket-wide historical number (e.g. 2 crashlooping pods when none are currently crashing), not the current state. Setting a fixed `stepInterval` on the query is ignored; the step stays range-derived. To show the current value regardless of the selected range, use a ClickHouse SQL scalar query anchored to server now (`toUnixTimestamp64Milli(now64(3))`) that keeps only samples from the last ~120 s (matching the scrape interval) and a ~1 h lookback for the fingerprint metadata; do not reference `{{.start_timestamp_ms}}`/`{{.end_timestamp_ms}}`. `SELECT count() AS value FROM (...)` returns a single row 0 on no match, so the panel renders 0 instead of "No Data". Confirm with two dry-runs: one over the normal range and one ending in the past — both must return the same current count.
