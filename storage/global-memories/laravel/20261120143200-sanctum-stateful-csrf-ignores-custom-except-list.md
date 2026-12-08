---
date: 2026-11-20
keywords: ["laravel", "sanctum", "csrf", "middleware"]
aliases: ["419 CSRF token mismatch SPA", "PreventRequestForgery except ignored", "stateful csrf"]
trigger-on: ["sso-login-throttle", "php-fpm-env-config"]
---

## A custom CSRF middleware subclass is ignored by Sanctum's stateful pipeline

`Laravel\Sanctum\Http\Middleware\EnsureFrontendRequestsAreStateful` builds its own pipeline and resolves the CSRF middleware as `config('sanctum.middleware.validate_csrf_token', config('sanctum.middleware.verify_csrf_token', VerifyCsrfToken::class))`. If `config/sanctum.php` only overrides `encrypt_cookies` — the default skeleton does — it falls through to the framework's stock class, which in Laravel 11+ is an **empty subclass** of `PreventRequestForgery` owning its own `$except = []`. Any `$except` list on your own subclass is therefore dead code for stateful (SPA) requests, while still working for the `web` group that names your class explicitly.

Consequence: endpoints meant to be CSRF-exempt (`forgot-password`, `reset-password`, `accept-invite`, SAML ACS) answer `419 CSRF token mismatch` whenever the XSRF cookie is missing or older than `session.lifetime` — typically the logged-out flows, i.e. exactly the ones a fresh browser hits.

Fix: point the key at your own class — `'validate_csrf_token' => App\Http\Middleware\PreventRequestForgery::class` — and keep `authenticate_session` / `encrypt_cookies` intact, because setting the key replaces the whole array. Note `->withoutMiddleware()` cannot remove it: the middleware lives inside Sanctum's pipeline, not the route's.

Reproduce without a browser: `POST` any stateful route with an `Origin` header matching `sanctum.stateful` and no cookie. Also note the guard short-circuits under `runningUnitTests()` (env must be exactly `testing`), so unit tests with `APP_ENV=phpunit` will actually execute it.
