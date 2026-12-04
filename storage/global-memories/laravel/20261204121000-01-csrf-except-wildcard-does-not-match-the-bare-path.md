---
date: 2026-12-04
keywords: ["laravel", "csrf", "except", "optional-segment"]
aliases: ["TokenMismatchException 419", "csrf exemption wildcard", "VerifyCsrfToken except"]
---

## A CSRF `$except` wildcard does not cover the bare path of an optional-segment route

Laravel matches `$except` entries through `ExcludesPaths::inExceptArray()` → `Request::is()` → `Str::is()`, which compiles `portal-api/v2/callback/*` into `^portal\-api/v2/callback/.*$`: the separator after the prefix is required, and `.*` may then be empty but the slash may not be missing. A route registered as `Route::post('callback/{path?}', …)` answers the URL `…/callback` with no trailing segment, so that exact request is **not** exempt and an external caller posting to the URL its own configuration names receives `419` with `TokenMismatchException`. The failure is silent from the app's side — nothing is dispatched before the token check — and it only appears once CSRF is actually enforced, so a codebase that previously bypassed the check carries the latent gap for years. Whenever a route's last segment is optional, list the bare path as its own `$except` entry next to the wildcard, and pin both with a middleware-level test.
