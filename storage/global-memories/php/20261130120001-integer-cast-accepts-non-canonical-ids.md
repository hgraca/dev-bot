---
date: 2026-11-30
keywords: ["php", "integer-cast", "parsing", "validation"]
---

## `(int)` normalises a non-canonical id into a different one

Parsing an id out of a string with `preg_match('/^prefix:(\d+):(\d+)$/')` and then `(int)` gives a
parse that looks strict and is not: `000001` and `99999999999999999999` both cast to an in-range
integer (`1`, and `PHP_INT_MAX`), so a malformed identifier silently resolves a row that exists. In
an endpoint that 404s on a bad id, that turns "unknown id" into "someone else's record".

Round-trip the digits instead:

```php
private static function isCanonical(string $digits): bool
{
    return (string) (int) $digits === $digits;
}
```

`0` survives, `007` and anything past the integer range do not. Anchor the pattern with `\z`, not
`$` — `$` also matches before a trailing newline.
