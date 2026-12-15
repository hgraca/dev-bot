---
date: 2026-12-11
keywords: ["signoz", "clickhouse_sql", "alert", "query_range", "end_timestamp"]
aliases: ["verify alert SQL", "test an alert query", "clickhouse alert rule"]
trigger-on: ["signoz-alert-sql-change"]
---

## Prove a ClickHouse alert query by running it with a pinned `$end_timestamp`

A repository's static validator for alert manifests checks JSON shape and annotation wiring, not SQL — a `clickhouse_sql` rule can pass every check while its query does nothing, because SigNoz substitutes `$start_timestamp` and `$end_timestamp` at evaluation time and nothing in the repo exercises them. Run the query through the `query_range` API instead (the `signoz_execute_builder_query` tool wraps it), passing the SQL as a query envelope inside `compositeQuery.queries`: `{"type":"clickhouse_sql","spec":{"name":"A","query":"…"}}`. Two traps: the request shape rejects `queryType`/`panelType` — those belong to the saved-alert document, not the request — and the substitution uses the request's own `start`/`end`, so pinning `end` to the instant you care about reproduces the state that triggered the alert, long after the objects involved are gone. Compare the old and new variant at that instant, then prove the change does not over-filter by running both against a super-set predicate of the same metric (matching `Running` pods instead of `Failed` ones) and requiring identical row counts.
