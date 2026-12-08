---
date: 2026-11-08
keywords: ["laravel", "migrations", "foreign-key", "index", "eloquent"]
aliases: ["index after constrained is dropped", "ForeignKeyDefinition index"]
trigger-on: ["laravel-migration-foreign-id", "multi-tenant-column"]
---

## `->constrained()` returns a `ForeignKeyDefinition`, so anything chained after it is dropped

`$table->foreignId('user_id')->nullable()->index()->constrained()` creates both the index and the foreign key, but `$table->foreignId('user_id')->nullable()->constrained()->index()` creates **only** the foreign key: `constrained()` returns a `ForeignKeyDefinition`, and `index()` called on it registers nothing so the index silently never exists. The failure surfaces much later as a schema test asserting index presence, or as slow queries. Declare `index()` before `constrained()`. A related trap in the same call: `constrained()` infers the table from the column name, so `order_id` points at `orders` — a model whose `$table` is `'order'` (singular) needs `->constrained('order')` or the migration dies with `relation "orders" does not exist`.
