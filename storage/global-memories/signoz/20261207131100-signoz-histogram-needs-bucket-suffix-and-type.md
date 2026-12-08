---
date: 2026-12-07
keywords: ["signoz", "metrics", "histogram", "debugging"]
aliases: ["zero series", "no data", "metricType histogram"]
trigger-on: ["signoz-histogram-query", "verify-metric-emitting"]
---

## A SigNoz histogram is never queried by its base name, and a zero-series result proves nothing until the query matches

SigNoz stores and serves a histogram under `<name>.bucket` (plus `.count`, `.sum`, `.min`, `.max`), and a query must name the `.bucket` form with `metricType: histogram` and `temporality: cumulative`. Querying the bare `<name>` returns zero series with no error, which is indistinguishable from "the metric stopped being emitted" — so a change can look silently broken when it is working. Before concluding a metric is missing, re-run the query in the same shape as a metric you know is live (same suffix, same aggregation, same filters) and confirm the old and new names are compared apples to apples; a `p95` over `.bucket` is a valid shape, the same metric without `.bucket` is not.
