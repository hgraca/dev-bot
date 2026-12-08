---
date: 2026-11-08
keywords: ["laravel", "multi-tenancy", "eloquent", "global-scope", "factory"]
aliases: ["tenant key stamping", "tenant_id missing", "withoutEvents bypass"]
trigger-on: ["eloquent-global-scope", "multi-tenant-model", "tenant-key-backfill"]
---

## A tenant key is written by three paths, and each one bypasses the other's hook

Stamping a tenant key (`tenant_id`, `account_id`) on Eloquent models covered only a third of the write paths before a suite proved it: a `creating` hook covers `Model::save()` but **not** factories, because `ModelFactory::make()` builds with `new $model` and never calls `newInstance()`; a `newInstance()` override covers `create()`/`firstOrNew()` but **not** factories, and is the only thing that survives `Model::withoutEvents()`, which seeders use and which drops every model event; and neither covers `upsert()`/`insert()`, because the query builder never touches a model at all. The observed symptom is zero rows rather than an exception when the global scope filters on the missing key, which is why it hid: hundreds of tests stayed green while factory-built rows silently belonged to nobody. Cover all three — `creating` hook, `newInstance()` for `$exists === false`, and an explicit key in every bulk write — and only then tighten the column to NOT NULL, since that turns each remaining gap into a loud failure instead of an empty result.
