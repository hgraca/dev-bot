---
date: 2026-11-25
keywords: ["laravel", "union", "order-by", "query-builder", "limit"]
trigger-on: ["laravel-union-order-by", "per-branch-limit"]
---

## A Laravel union branch can carry its own ORDER BY and LIMIT — if it is built before `union()`

`Builder::orderBy()` and `Builder::limit()` divert to `unionOrders`/`unionLimit` only when unions already exist (`vendor/.../Query/Builder.php`), and `Grammar::compileUnion()` wraps every member — including the base select — in parentheses. So building each branch completely, `orderBy` and `limit` included, and _then_ calling `->union()` produces `(SELECT … ORDER BY … LIMIT 50) UNION (SELECT …)`: each branch orders and truncates on its own. This makes relevance-aware truncation possible without `fromSub`, window functions or restructuring the query, which is why an "impossible" rank-before-limit fix turned out to be two `orderByRaw` call sites. Verify the compiled SQL with `toSql()` rather than trusting the docs; the ordering _between_ branches is still not guaranteed, so display order has to be applied afterwards.
