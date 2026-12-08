---
date: 2026-09-18
keywords: ["php", "php-overlay", "money", "minor-units"]
trigger-on: ["php-overlay-money", "money-minor-units"]
---

## php-overlay `Money` reads an amount without decimals as MINOR units

`new Money(Number|int|float|string $amount, Currency $currency)` branches on `Number::hasDecimals()` (which is `getScale() !== 0`): with decimals it uses `BrickMoney::of()`, otherwise `BrickMoney::ofMinor()`. So `new Money(new Number(6500), Currency::EUR())` is **65.00 EUR**, not 6500 — a hundredfold error that only appears for whole-number amounts, which is exactly what a printed figure like `6500` parses to (`json_decode` gives an int, and `new Number(6500)` keeps scale 0). `new Number(6500.0)` keeps a `.0`, so it takes the correct branch — which is why tests written with float literals pass while real data corrupts.

Related traps in the same area: `Money::getAmount()` returns a **string**; `MoneyCaster::set()` requires a `Money` while `UuidCaster::set()` requires the value object (passing a raw uuid string throws `Call to a member function getValue() on string`); and `IntIdCaster::set()` accepts both an int and the value object. When building a Money from an externally-supplied amount, normalise the scale first: `$amount->hasDecimals() ? $amount : $amount->round(4)`.
