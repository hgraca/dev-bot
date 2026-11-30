---
title: "SigNoz"
description: "Observability platform integration."
commands: ["find-db-performance-issues"]
mcps:
  signoz: "Observability — dashboards, alerts, queries"
---

SigNoz observability platform integration with 13 skills for full lifecycle: dashboards, alerts, queries, views, investigation, setup, ClickHouse queries, and docs search.

## Configuration

No project configuration is required.

## Response shapes (server v0.14.0)

The server is inconsistent about envelopes, and the difference decides how you index a result:

- `signoz_search_logs` and `signoz_search_traces` return a **JSON string**, payload at
  `data.data.results`, followed by a `note: …` line after the JSON. Parse only up to that `note:` —
  parsing the whole string throws.
- The alert tools (`signoz_list_alerts`, `signoz_list_alert_rules`) return **objects**, not strings.
- `signoz_get_field_keys` returns a string (`data.keys`); `signoz_get_field_values` returns an object
  (`data.values`).

An unknown filter key is **not** silent: the answer carries `data.warning.warnings[]` naming the key,
even though the tool's own parameter help says unknown keys hard-error. Read that warning before
concluding "nothing matched". Keys differ between logs and traces, so discover them with
`signoz_get_field_keys` first.

## See also

- [Module Reference](/module-reference) — full module directory
