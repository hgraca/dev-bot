---
date: 2026-12-02
keywords: ["php", "phpstan", "mixed", "array-shape", "cast"]
aliases: ["cannot cast mixed to string", "declare array shape instead of casting"]
trigger-on: ["phpstan-strict-cast", "untyped-array-payload"]
---

## PHPStan rejects casting `mixed`, so declare the source's array shape instead

With this codebase's PHPStan setup, `(string) $payload['id']` on an `array<string, mixed>` is an error — `Cannot cast mixed to string`, `Cannot cast mixed to int`. Casting is not narrowing, and the analyser says so. The fix is not a smarter cast: give the producer of the array a precise shape docblock (`@return array{id: string, uuid: string, …}`) and the consumers inherit real types with no cast at all.

When a field genuinely cannot be narrowed — a MongoDB `_id` is `mixed` to PHPStan however the model documents it — declare that one field `mixed` in the shape and validate at runtime (`is_int($id) || is_string($id)` else throw). That keeps the type honest and the failure loud.

The trap: casts on `mixed` compile and silently coerce. Three separate fields in one change were wrong this way (`Collection` cast to array serialised its internals; `(int)` truncated a 24-char ObjectId to its leading digits; `(string) null` became `""`). A declared shape makes each of those a compile-time complaint instead of a corrupted payload.
