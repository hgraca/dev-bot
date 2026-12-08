---
date: 2026-10-23
keywords: ["signoz", "cumulative-counter", "increase", "first-sample"]
---

## A cumulative counter's first export is invisible to `increase` and `rate`

A monotonic counter whose first exported sample already contains the increment has no zero baseline, so the
queried series simply starts at that value. SigNoz computes `increase` as last-minus-first across the window, so
four flat samples at 0.471 yield no rows at all — both `increase` and `rate` return empty, and `latest` is
rejected outright for monotonic counters ("Valid values: rate, increase"), leaving no time aggregation that
surfaces the value. Consequence: any panel or alert built on `sum(increase(metric))` silently misses the first
increment after each process start, i.e. once per pod lifetime, so a cost or counter panel undercounts by one
event per restart. Confirm ground truth with raw samples instead —
`SELECT count(), min(value), max(value) FROM signoz_metrics.distributed_samples_v4 WHERE metric_name = '...'` —
and read attributes from `distributed_time_series_v4` (`attrs`, `resource_attrs`). Remedies, in order of
preference: emit delta temporality (`OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE=delta`, which changes
the behaviour of every metric), compute increases from raw samples in ClickHouse with reset handling, or accept
and document the off-by-one.
