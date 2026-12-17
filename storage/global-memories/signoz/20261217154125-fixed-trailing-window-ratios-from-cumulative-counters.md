---
date: 2026-12-17
keywords: ["signoz", "clickhouse", "metrics", "dashboard", "cumulative-counter"]
---

## Fixed trailing-window ratios from cumulative OTel counters in a SigNoz dashboard panel

A dashboard panel that must show a ratio over a fixed trailing window (for example last 1m and last 1h regardless of the dashboard time range) cannot use a builder query, whose scalar aggregates over the dashboard range. Use a ClickHouse SQL scalar panel over `signoz_metrics.distributed_samples_v4` joined to `distributed_time_series_v4_1day` on `fingerprint`: per fingerprint take `argMaxIf(value, unix_milli, unix_milli <= end)`, the same at `end - window`, and use `greatest(v_end - v_start, 0)` as the window's increment (missing baseline returns the type default 0, which is right for a series born in the window). Take the series attributes from `JSONExtractString(labels, '<key>')` and resource attributes from `resource_attrs['<key>']`; `env` is a column on both tables. Guard the ratio with `if(sum(inc) = 0, 0, sumIf(...) / sum(inc) * 100)` — dividing by zero yields null. Validate the panel SQL through the SigNoz query API before shipping, using an existing label as a stand-in while the new label is not yet emitted. A trailing-window increment is already a per-window count: dividing it by the window length again silently reports a per-second rate.
