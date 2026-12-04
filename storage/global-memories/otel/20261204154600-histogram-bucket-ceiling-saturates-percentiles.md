---
date: 2026-12-04
keywords: ["otel", "histogram", "explicit-bucket-boundaries", "percentile"]
aliases: ["p50 equals p95 equals p99", "percentile pins at top bucket", "+Inf bucket saturation"]
trigger-on: ["otel-histogram", "explicit-bucket-boundaries"]
---

## Percentiles that all read the top bound mean the buckets, not the data

A histogram created with `ExplicitBucketBoundaries` cannot express any value above its highest finite bound: everything slower lands in the `+Inf` bucket, and a percentile falling there is reported as the top finite bound. The signature is p50, p95 and p99 returning an identical value with no variation — a queue-wait metric reading exactly `10` at every timestamp while the real waits were minutes. Widen the boundary list before trusting such a percentile. Two follow-ons matter when you do: boundaries are part of a metric series' identity, so new `le` series appear at rollout while old pods keep emitting the old set, and a View declared in the MeterProvider silently overrides the instrument's advisory boundaries altogether.
