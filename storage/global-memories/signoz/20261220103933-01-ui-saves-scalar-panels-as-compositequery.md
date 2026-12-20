---
date: 2026-12-20
keywords: ["signoz", "dashboard", "CompositeQuery", "clickhouse_sql"]
aliases: ["UI-saved dashboard plugin shape", "signoz/CompositeQuery", "panel query plugin"]
---

## A dashboard saved by the web UI re-shapes its scalar query plugins

A dashboard query persisted by the SigNoz web UI changes shape: a time-series panel keeps the
direct `signoz/ClickHouseSQL` plugin (`.spec.queries[0].spec.plugin.spec.query`), while a scalar
table panel is re-saved as `signoz/CompositeQuery` wrapping one entry
(`.spec.plugin.spec.queries[0]` with `type: "clickhouse_sql"` and `spec.query`). A test or tool
that reads `.plugin.spec.query` for every panel breaks on the UI-saved ones — read the SQL and
the kind from either shape. A UI save also normalises unrelated fields (layout, decimal
precision, `refreshInterval`), so export the live record and diff it rather than hand-merging.
