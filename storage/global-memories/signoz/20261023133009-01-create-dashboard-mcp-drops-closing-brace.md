---
date: 2026-10-23
keywords: ["signoz", "create-dashboard", "mcp", "json-parse"]
---

## `signoz_create_dashboard` loses a closing brace on nested query payloads

Creating a dashboard through the SigNoz MCP tool failed four consecutive times with
`Invalid input ... JSON Parse error: Expected '}'`, for payloads with one panel and with two, shallow and deep.
The argument text the server received ended each panel's `queries` array as `limit":100}}}]}}}` — three closing
braces where the schema needs four (builder spec, plugin, query spec, query object) — and was byte-identical
across rewrites, while the same structure on disk parsed cleanly under `jq`. The loss therefore happens in
argument serialisation, not in the payload itself. Workaround that does land the dashboard: `POST` the
validated JSON to the SigNoz HTTP API (`/api/v2/dashboards`, header `SIGNOZ-API-KEY`) or import it through the
UI. Verify afterwards with `signoz_get_dashboard`: the server rewrites `formatting.unit` to `""` when omitted
and derives an immutable machine name from `spec.display.name`, so neither is an error.
