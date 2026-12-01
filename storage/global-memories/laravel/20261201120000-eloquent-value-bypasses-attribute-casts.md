---
date: 2026-12-01
keywords: ["laravel", "eloquent", "casts", "query-builder", "boolean"]
---

## `value()` and `pluck()` bypass Eloquent casts

`Model::query()->whereKey($id)->value('is_backoffice')` returns the raw column
value — `1`/`0` on MySQL — not the `boolean` produced by the model's `casts()`.
A strict `=== true` therefore fails and the code silently takes the wrong branch;
this shipped a bug where a back-office actor was recorded as a customer and was
only caught in review.

Either cast the result (`(bool) $value`) or read the attribute off a loaded model
(`$model->is_backoffice`, which is cast). The same applies to `pluck()` and to any
`DB::table()` query.
