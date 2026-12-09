---
date: 2026-12-09
keywords: ["laravel", "migration", "double", "unsignedDecimal", "rawColumn"]
aliases: ["double(5,2)", "float precision", "schema builder"]
trigger-on: ["laravel-migration-column-types"]
---

## Laravel 11+ `double()` ignores precision and `unsignedDecimal()` is gone

Since Laravel 11 the schema builder's `$table->double('col')` takes no total/places, and the MySQL/MariaDB grammar always emits plain `double`, so reproducing a legacy `double(5,2) unsigned` column is impossible with the fluent API. `unsignedDecimal()` (and the other `unsigned*` float helpers) was removed; calling it is a fatal error. To match an existing DDL exactly, use `$table->rawColumn('charge_percentage', 'double(5,2) unsigned')` (Laravel still appends `NOT NULL` / `NULL` modifiers to raw columns) and `$table->decimal('col', 8, 1)->unsigned()` for unsigned decimals. Verify with `SHOW CREATE TABLE` after migrating, since a plain `double` passes migrations silently.
