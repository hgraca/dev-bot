---
date: 2026-12-19
keywords: ["otel", "collector", "count-connector", "span-metrics"]
aliases: ["countconnector", "<ORG>.log.records", "span counter"]
---

## OTel count connector emits delta counters only when a condition matched

The collector's `count` connector derives metrics from `spans`/`logs`/`metrics` with OTTL `conditions` (ORed)
and `attributes` (span attributes > scope > resource). The emitted metrics are **delta** sums, and a metric is
only emitted for a condition that matched at least one record — there is no zero emission, so an "error"
counter simply does not exist until the first matching record, and a panel computing a ratio from it must
tolerate the missing series. The connector is **stateful**: all records for one metric must pass a single
collector instance (a single-replica Deployment — a DaemonSet would split the stream and undercount). Span
conditions use the span context: `span.kind == SPAN_KIND_SERVER`, `span.attributes["http.request.method"] != nil`,
`span.attributes["http.route"] == nil or IsMatch(..., regex) == false`, `Int(span.attributes["..."]) >= 500`.
Counting at a gateway that all records pass through keeps the cardinality bounded to the listed attributes.
