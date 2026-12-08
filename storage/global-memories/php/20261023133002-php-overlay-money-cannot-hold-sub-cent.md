---
date: 2026-10-23
keywords: ["php", "php-overlay", "money", "sub-cent", "currencydecimals"]
---

## php-overlay `Money` cannot hold sub-cent amounts — it throws on more than 2 decimals

`Money` delegates to Brick\Money and rejects any amount with more decimals than the currency allows: constructing it with a `Number` holding three decimals raises `CurrencyDecimalsExceededException` ("at most 2 allowed"), and `Money::USD(new Number('0.003'))` is therefore not a value, it is an exception. The practical consequence is that anything priced at per-token rates — LLM batch costs land in the $0.001–$0.01 range for small jobs — rounds to cents and reads as zero, so a money type used for telemetry either loses the value entirely or must be rounded first.

Keep both representations when the precise figure matters: build `Money` from `$cost->round(2)` for display/serialisation, and carry the unrounded amount (a plain float, or micro-units as an int) alongside it for metrics and aggregation. Rounding early is silent data loss, not a formatting choice.
