---
date: 2026-12-09
keywords: ["laravel", "eloquent", "caster", "money", "brick"]
---

## A cast can write a value it cannot read back

`<ORG>\PhpOverlay\Casters\MoneyCaster` implements both directions asymmetrically: `set()` writes
`$value->amount->getFloat()` with no scale validation, while `get()` rebuilds `new Money($value, $currency)`,
which Brick rejects when the stored scale exceeds the currency's decimals
(`CurrencyDecimalsExceededException`). The asymmetry is deliberate — a draft may hold an over-precise
amount — but it means a model can persist data that throws on every later read of that attribute.

Consequences when a domain needs to tolerate it: add raw accessors (`getRawAmount()` / `setRawAmount()`)
that go through `getAttributes()` / `setRawAttributes()`, make every read of the column use them, and keep
`Money` construction to the boundary that does arithmetic (round there first).

This bites hardest in `Model::transformModelValue()`: an exception thrown inside a cast surfaces from
`__get()`, so the stack trace names the caller, never the cast — the cast is the second frame.
