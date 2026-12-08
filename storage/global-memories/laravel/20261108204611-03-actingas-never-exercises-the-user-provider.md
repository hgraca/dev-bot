---
date: 2026-11-08
keywords: ["laravel", "actingAs", "testing", "auth"]
aliases: ["actingAs bypasses provider", "retrieveById not covered", "auth test gap"]
trigger-on: ["laravel-feature-test", "auth-regression"]
---

## `actingAs()` never touches the user provider — auth regressions pass green

`$this->actingAs($user)` puts the model straight on the guard, so `SessionGuard::user()` returns it from memory and `retrieveById()` is never called. A suite where every authenticated test uses `actingAs()` therefore cannot catch anything that breaks the provider: a tenant-scoped `User` model, a custom provider, a global scope on the auth model.

That is exactly how 384 green tests shipped a production 500 on every dashboard load — the login lookup threw as soon as a second tenant existed, and no test ever logged in for real.

Cover the provider with at least one test that does:

```php
$this->post('/login', ['email' => $user->email, 'password' => 'password'])->assertRedirect();
forgetGuardsAndContext();      // app(TenantContext::class)->clear(); app('auth')->forgetGuards();
$this->get('/dashboard')->assertOk();
```

Without `forgetGuards()`, the guard instance is reused across requests inside the test process and the second request still answers from memory — the test passes for the wrong reason.
