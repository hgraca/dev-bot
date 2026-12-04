---
date: 2026-12-04
keywords: ["signoz", "signoz_query_metrics", "mcp", "json-parsing"]
trigger-on: ["signoz-mcp-tools", "signoz-query-metrics"]
---

## SigNoz MCP metric queries return an object or a JSON string, depending on payload size

`signoz_query_metrics` answers with a plain object for small results and with a single JSON **string** for larger ones — the string being the object followed by a `[Decisions applied]` block listing the auto-fetched metric type, temporality, aggregations and limits. Reading `.data.data.results` off the string form yields `undefined`, so the natural guard `rows?.length ?? 0` reports **zero rows** for a query that returned data, and the conclusion "the metric has no series in this window" is exactly wrong. It bit twice on the same session before the payload shape was checked.

Handle both shapes at the boundary, and cut the trailing block before parsing:

```js
function parse(r) {
  if (typeof r !== "string") return r;
  const cut = r.indexOf("\n[Decisions");
  const body = cut === -1 ? r : r.slice(0, cut);
  try {
    return JSON.parse(body);
  } catch {
    return JSON.parse(body.slice(0, body.lastIndexOf("}") + 1));
  }
}
```

Observed on `signoz_query_metrics` (small payloads object, large ones string) while `signoz_check_metric_cardinality` answered with an object at ~510 values per key. Treat the shape as unguaranteed for every SigNoz MCP tool and never infer "no data" from a falsy `.data` before checking `typeof result === "string"`.

A neighbour of this trap, same session: `signoz_check_metric_cardinality` returns every value it has per attribute key — ~510 pod names for `host.name` — which is unusable when you want one attribute's cardinality. Query `signoz_query_metrics` grouped by that attribute and read the group labels instead.
