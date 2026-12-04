---
date: 2026-12-04
keywords: ["signoz", "histogram", "p95", "bucket"]
aliases: ["histogram_quantile ceiling", "p95 saturates at top bucket", "unreachable percentile threshold"]
---

## A histogram percentile cannot exceed the highest finite bucket

`spaceAggregation: p95` on a `*.bucket` metric is a `histogram_quantile` over the bucket bounds, so what it reports is clamped by the largest finite `le`: a histogram that ends at `le="10"` and then `+Inf` yields a p95 that saturates at 10 seconds however long the real tail runs, and a threshold above it can never fire. This fails silently — the query answers, the panel draws a plausible line, and the alert simply never triggers. Before writing a latency or wait-time threshold, read the bucket bounds (metric cardinality on the bucket metric lists the `le` values) and confirm one exists above the threshold. When none does, the alternatives each carry a cost: a `_max` gauge is dominated by a handful of outliers, and a mean hides the tail — which is why widening the histogram's buckets in the emitting library is usually the correct fix rather than a cleverer query.
