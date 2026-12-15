---
date: 2026-12-14
keywords: ["laravel", "mongodb", "eloquent", "phpstan", "builder"]
trigger-on: ["mongodb-eloquent-query-override", "laravel-mongodb-builder-type"]
---

## MongoDB Eloquent `query()` overrides must type the MongoDB builder in PHPStan

Since mongodb/laravel-mongodb 5.13, the `DocumentModel` trait declares `@method Builder<static> newQuery()` with `Builder` bound to `MongoDB\Laravel\Eloquent\Builder`. A model overriding the static `query()` method whose `@var` or `@return` pins `Illuminate\Database\Eloquent\Builder` now fails PHPStan with `return.type` ("should return MongoDB\Laravel\Eloquent\Builder<static> but returns Illuminate\Database\Eloquent\Builder<static>"). Remove the stale annotation so the inherited `newQuery()` type flows through, and in concrete subclasses that document `query()` with `@return Builder<Model>` import `MongoDB\Laravel\Eloquent\Builder` instead of the Illuminate class — its `@template TModel of Model` and `where(): $this` keep the existing docblocks valid while exposing the MongoDB-only builder methods (`whereNot()`, `raw()`, `search()`, `vectorSearch()`).
