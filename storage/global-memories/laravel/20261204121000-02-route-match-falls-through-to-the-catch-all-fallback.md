---
date: 2026-12-04
keywords: ["laravel", "route-fallback", "isFallback", "phpunit"]
aliases: ["every exempt path is a route", "catch-all fallback route", "vacuous route assertion"]
---

## `Route::getRoutes()->match()` falls through to the catch-all fallback, so a route assertion can be vacuous

`Route::getRoutes()->match(Request::create($path, 'POST'))` answers with the application's catch-all fallback when nothing else matches — and `RouteServiceProvider::fallback()` registers it through `match(Router::$verbs, '{fallbackPlaceholder}')`, so the returned route carries every verb including `POST`. A test that only asserts `assertContains('POST', $route->methods())` therefore passes for a path that is not registered at all: delete the real route, rename it, or move its prefix, and the test stays green while the config it was meant to guard becomes dead. Assert `self::assertFalse($route->isFallback, $path)` before the method assertion; a genuine hit reports `fallback = false`, an unmatched path reports `fallback = true` and the `GET,HEAD,POST,PUT,PATCH,DELETE,OPTIONS` set.
