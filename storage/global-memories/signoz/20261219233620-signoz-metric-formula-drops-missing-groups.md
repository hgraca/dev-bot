---
date: 2026-12-19
keywords: ["signoz", "dashboard", "formula", "metric-query"]
aliases: ["metric formula inner join", "formula panel empty", "reduceTo", "delta counter sum"]
---

## SigNoz metric formula panels drop groups missing from a query

A dashboard panel composed as two metric builder queries plus a formula (e.g. `(B - A) / B * 100`) joins the
results on the group: a group present only in B disappears from the result instead of being treated as zero, and
if one query's metric has never been received the whole formula returns no rows. Compute the ratio in a single
ClickHouse SQL query with conditional aggregation instead (`sumIf(value, …)`, `nullIf(…, 0)` guard) — every
group with a denominator gets a row and a missing numerator reads as 0 %. Also: a scalar metric builder query
must set `reduceTo` or the query service rejects it (`VALIDATION_FAILED … reduceTo is required … scalar request
type`); `disabled: true` base queries still evaluate for a formula (the repo pattern for formula-only panels);
and for delta-temporality counters (type sum, temporality delta) the matching aggregation is
`timeAggregation: sum` — `rate`/`increase` are for cumulative counters. `labels` JSON on metric series carries
the resource attributes too, and the fingerprint includes `__name__` (no fingerprint is shared across metrics).
