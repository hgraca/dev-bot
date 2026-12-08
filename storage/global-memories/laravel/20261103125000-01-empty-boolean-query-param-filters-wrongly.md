---
date: 2026-11-03
keywords: ["laravel", "request-has-filled", "boolean-filter", "query-params"]
aliases: ["empty query param becomes false", "nullable boolean filter silently narrows"]
trigger-on: ["laravel-boolean-query-filter"]
---

## `has()` plus `boolean()` turns an empty query param into a real `false` filter

`$request->has('flag')` delegates to `Arr::has`, so a key that is present holding `null` counts as sent. After the `ConvertEmptyStringsToNull` middleware, `?flag=` arrives as `null`, `has()` returns `true`, and `$request->boolean('flag')` — `filter_var(null, FILTER_VALIDATE_BOOLEAN)` — returns `false`. A filter written as `$request->has('flag') ? $request->boolean('flag') : null` therefore reads "present but empty" as an intentional `false` and silently narrows the result set (for example, showing only non-third-party bookings) instead of applying no filter at all.

Use `filled()` instead. It is `!isEmptyString()`, where `isEmptyString` is `!is_bool($value) && !is_array($value) && trim((string) $value) === ''` — so `null` and `''` are not filled, while `false`, `0` and `'0'` are. That is exactly the distinction a boolean filter needs: "no value supplied" versus "the value false".

The trap applies to any `nullable|boolean` rule, because that rule accepts `0`, `1`, `'0'`, `'1'` and null without casting, so the controller — not the validator — has to separate absence from `false`.
