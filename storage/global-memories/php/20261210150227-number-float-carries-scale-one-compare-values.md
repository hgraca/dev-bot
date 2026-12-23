---
date: 2026-12-10
keywords: ["php", "Number", "getScale", "php-overlay", "decimals"]
aliases: ["phantom decimal", "trailing zero scale", "too many decimals"]
---

## `new Number(float 14.0)` carries a scale-1 "14.0" — compare values, never `getScale()`

`<ORG>\PhpOverlay\Math\Number::__construct` converts any whole float with
`sprintf('%.1F', $n)`, so `new Number(14.0)` holds `"14.0"` with `getScale() === 1`, while
`new Number(14)` (int) and `new Number("14")` are scale 0. Anything that validates decimals with
`getScale() > $currency->getDecimalPlaces()` therefore rejects an amount that carries no real
precision the moment a controller passes `$request->float(...)`: a JPY breakfast of `14` fails with
"Too many decimals given ... only 0 allowed".

Validate the value instead of the string that carried it:
`$value->equals($value->round($maxAllowedDecimals)) === false`. That matches
`Money::__construct`, which only rejects genuine excess precision, and it is the predicate
`Invoice::amountsOutsideCurrencyPrecision()` already uses. `getScale()` measures how the number was
_written_; money rules are about what the number _is_.
