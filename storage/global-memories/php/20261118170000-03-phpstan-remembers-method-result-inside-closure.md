---
date: 2026-11-18
keywords: ["php", "phpstan", "phpstan-impure", "nullCoalesce.expr"]
aliases: ["Expression on left side of ?? is always null", "double-checked locking phpstan"]
---

## PHPStan assumes a repeated method call returns the same value — mark DB readers @phpstan-impure

In double-checked locking (`$this->find($k) ?? $lock->block(10, fn () => $this->find($k) ?? $this->import($k))`) PHPStan reports `Expression on left side of ?? is always null` on the inner call: it remembers that the outer `find($k)` was null on the `??` branch and assumes the same pure call inside the closure is null too. The method reads the database, so annotate it `/** @phpstan-impure */` instead of suppressing the error. Separately, `Lock::block()` returns `mixed`, so assign its result to a variable with `/** @var Flight $flight */` before returning it from a typed method.
