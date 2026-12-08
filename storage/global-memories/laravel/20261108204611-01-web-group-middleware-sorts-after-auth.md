---
date: 2026-11-08
keywords: ["laravel", "middleware", "priority", "auth"]
aliases: ["middleware order", "appendToPriorityList", "auth runs first"]
trigger-on: ["laravel-middleware-order", "laravel-request-context"]
---

## Middleware appended to the `web` group runs _after_ `auth`, not before it

`$middleware->web(append: [TenantContext::class])` does not guarantee that middleware runs before the route's `auth` middleware. Laravel sorts the resolved pipeline by its middleware priority list, and `Illuminate\Auth\Middleware\Authenticate` (via `AuthenticatesRequests`) is on that list while an appended group member is not — so the sorted order puts `auth` first, and the stack trace of any failure inside `Authenticate` will not even show the appended middleware.

Symptom that gave it away: a tenant-scoped `User` model, two tenants in the database, and `SessionGuard->user()` throwing "no context" even though a middleware was supposed to have set it. Fix by placing the middleware in the priority list explicitly:

```php
$middleware->appendToPriorityList(\Illuminate\Session\Middleware\StartSession::class, SetTenantContext::class);
```

It must come after `StartSession` (it reads the session user) and before `Authenticate` (which reads the user back through the model). Any middleware that establishes request context other middleware depends on needs this treatment.
