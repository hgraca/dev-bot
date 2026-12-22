---
date: 2026-12-22
keywords: ["signoz", "dashboard", "clickhouse-sql", "variables"]
aliases: ["NO_COMMON_TYPE String Array(String)", "dashboard variable IN", "single-select variable array", "= $environment"]
trigger-on: ["signoz-dashboard-variable-filter"]
---

## Dashboard variables substitute as ClickHouse literals — compare with IN, never = or IN ($var)

In SigNoz v0.153 the query service replaces every variable reference (`$name`, `{{name}}`, `{{.name}}`, `[[name]]`) in ClickHouse SQL and builder filters with the ClickHouse literal of the variable's value. The UI persists variable selections in localStorage (`@signoz/dashboard-v2`), so even a single-select ListVariable can be sent as an array `['production']` (e.g. a selection persisted before the variable was single-select) while a fresh default is sent as a scalar `'production'`. `field = $var` fails with `code: 386` `There is no supertype for types String, Array(String)` when the value is an array, and `IN ($var)` renders `IN (['production'])`, which fails for arrays too. `field IN $var` works for both a scalar and an array right-hand side (ClickHouse accepts a scalar on the right of `IN`), so list-variable comparisons — including `if($var = 'auto', ...)` expressions — belong as `IN`. Builder filters follow the same substitution. Verify a panel without touching it by sending its stored query to `/api/v5/query_range` (or the SigNoz MCP `signoz_execute_builder_query`) with the panel's `variables` map, once with an array value and once with a scalar. Text variables always send a scalar and may keep `=`.
