---
date: 2026-12-09
keywords: ["laravel", "decimal", "phpunit", "mysql", "not-null-default"]
aliases: ["assertSame fails on decimal", "decimal column returns string"]
trigger-on: ["eloquent-attribute-defaults", "phpunit-assertions-on-db-values"]
---

## A decimal column reads back as a string, and its NOT NULL default is `''` not null

Asserting on values Eloquent read straight from the database needs the column's real shape, not the model's intent. `decimal(…)` columns come back as strings (`'0.0000'`), so `assertSame(0.0, $row->percentage_revenue)` fails while the value is equal — cast both sides (`assertSame((float) $spec->value, (float) $row->value)`) or assert with `assertEquals`. A `NOT NULL` text column defaults to `''`, so a written `null` is coerced to the empty string (and fails outright under strict SQL mode): when a spec's "not set" must become the column default, write the default explicitly (`?? ''`) rather than passing null, and assert `assertEmpty` rather than `assertNull`. Both traps cost a round trip each on the same test; checking `information_schema.columns` (`is_nullable`, `column_default`, `data_type`) for the four columns in question answered it in one query.
