---
date: 2026-11-23
keywords: ["laravel", "eloquent", "UPDATED_AT", "explicit_defaults_for_timestamp", "mysql"]
aliases: ["created_at doesn't have a default value", "WithoutTimestamps"]
---

## For a table with only `created_at`, set `UPDATED_AT = null` instead of disabling timestamps

A model whose table has `created_at` but no `updated_at`, marked `#[WithoutTimestamps]` (or `$timestamps = false`), inserts without `created_at` and relies on the database default. MariaDB (and MySQL with `explicit_defaults_for_timestamp=OFF`) silently gives the first TIMESTAMP column `DEFAULT CURRENT_TIMESTAMP`, so it works locally and in prod; MySQL 8 in CI has `explicit_defaults_for_timestamp=ON` and fails with `Field 'created_at' doesn't have a default value`. Keep timestamps on and declare `public const UPDATED_AT = null;` — Eloquent then fills `created_at` itself and skips `updated_at`, which works on every engine.
