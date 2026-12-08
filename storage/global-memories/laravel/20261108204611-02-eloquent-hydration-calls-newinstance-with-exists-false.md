---
date: 2026-11-08
keywords: ["laravel", "eloquent", "newInstance", "hydration"]
aliases: ["Builder::newModelInstance", "newInstance exists false", "model hydration hook"]
trigger-on: ["eloquent-model-override", "multi-tenant-model"]
---

## Eloquent hydrates through `newInstance($attributes)` — with `$exists = false`

Overriding `Model::newInstance($attributes, $exists)` is the documented way to stamp data on models created by factories (which do `new $model`, bypassing model events). The trap: `Builder::newModelInstance()` calls `$this->model->newInstance($attributes)->setConnection(...)` — no `$exists` argument — so **hydration of query results also arrives with `$exists === false`**.

Inside such a hook, never _resolve_ anything that can throw or write, or every read becomes a create-shaped call. Here the hook called the tenant resolver `Tenant::currentId()` (which throws when ambiguous), so any query without a tenant threw **even through `withoutGlobalScopes()`** — the escape hatch itself went through the override.

```php
if (! $exists && $model->tenant_id === null) {
    $model->tenant_id = app(TenantContext::class)->id()?->value; // read, never resolve
}
```

Keep the strict resolution in the `creating` event, where a write genuinely needs a tenant and failing closed is correct.
