---
date: 2026-12-10
keywords: ["php", "Money", "ofMinor", "php-overlay", "minor-units"]
aliases: ["100x money error", "scale zero means cents", "ofMinor trap"]
---

## `new Money(new Number(80), EUR)` is **0.80** — a scale-0 amount is read as minor units

`<ORG>\PhpOverlay\Finance\Money::__construct` branches on `hasDecimals()`: a `Number` with scale 0
goes to `BrickMoney::ofMinor(...)`, so `80` means 80 cents. Measured: `Money(Number(80), EUR)` is
`0.80`, `Money(Number("80.00"), EUR)` is `80.00`, and both are `80` in a zero-decimal currency such
as JPY.

The `->float()` casts scattered through the HTTP controllers are what keep this path unreachable —
`Number::__construct` turns a whole float into a scale-1 `"80.0"`. Removing such a cast "for
hygiene" can therefore turn an invoice line item of `80` into `0.80` if anything downstream builds a
`Money` from that command value (e.g. `CreateInvoiceLineItemHandler` does exactly that). Pass the
major-unit string (`"80.00"`) when a `Money` will be constructed, not a bare integer.
