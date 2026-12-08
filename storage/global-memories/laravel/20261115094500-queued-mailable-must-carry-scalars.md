---
date: 2026-11-15
keywords: ["laravel", "queued-mailable", "tenancy", "eloquent-global-scope"]
trigger-on: ["queued-mailable-tenancy-scope", "mailable-model-serialization"]
---

## A queued Mailable must not hold a model that a global scope filters

`SerializesModels` restores a queued mailable's models by id through `newQuery()`, which re-applies every global scope. Under a fail-closed tenancy scope (`Builder::where('tenant_id', Tenant::currentId()->value)`, where `currentId()` throws when no context is set), a queue worker has no tenant, so restoring the model throws before the mail renders — every send fails, not just the field that motivated the change. Passing the model anyway also drags its relations and their scopes into the worker.

Pass scalars instead: resolve the subject, body, locale-formatted date, display name and URLs while the request still has a tenant, and let the mailable hold only strings. If the markable data genuinely must be read in the worker, create the job with the id, load it with `withoutGlobalScopes()`, then run the work inside the tenant scope (`useTenant($id, ...)`) — the job pattern, not the mailable pattern. Laravel's own docs do not warn about this; it only shows up under a tenant-scoped global scope.
