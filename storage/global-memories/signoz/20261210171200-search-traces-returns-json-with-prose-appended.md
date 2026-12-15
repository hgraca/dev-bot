---
date: 2026-12-10
keywords: ["signoz", "mcp", "traces", "json"]
---

## signoz_search_traces returns JSON with prose appended

The MCP tool appends a human sentence after the JSON object, for example:

```
{"data":{"data":{"results":[…]}}}
… 10 rows (limit 10) — more results likely exist (hasMore=true). Fetch the next page with offset=10.
```

so a plain `JSON.parse(body)` throws at the first character of the trailing text. Slice to the last
`}` before parsing (`body.slice(0, body.lastIndexOf("}") + 1)`), and page with **`offset`**, not
`cursor` — the prose names the parameter.

Two related limits: `signoz_aggregate_traces` answers HTTP 500 for `groupBy: ["kind_string"]` and
`groupBy: ["isEntryPoint"]`, while `groupBy: ["name"]` works; and `signoz_search_traces` silently
returns no rows when `limit` is above 10, so request 10 and page.
