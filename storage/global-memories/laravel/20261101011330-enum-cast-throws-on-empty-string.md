---
date: 2026-11-01
keywords: ["laravel", "enum", "cast", "ValueError"]
---

## An empty string in an enum-cast column 500s every page that hydrates it

`'rsvp_source' => RsvpSource::class` on a nullable string column is safe for `NULL` and for real case values — but `''` (or any value that is not a case) throws `ValueError: "" is not a valid backing value for enum ...` from `HasAttributes` the moment the model is hydrated. One stray row takes down every listing that touches it, not just the field's display.

Nullable columns do not protect against this: a form, an old writer, or an import can store `''` where `NULL` was meant.

Two-part fix:

1. Repair the data in a migration — `update guests set rsvp_source = null where rsvp_source not in (...)` — so `down()` can be a no-op (the discarded values carried no information).
2. Make the cast tolerant with an accessor instead of the enum cast:

```php
protected function rsvpSource(): Attribute
{
    return Attribute::make(
        get: fn (?string $value) => $value === null ? null : RsvpSource::tryFrom($value),
        set: fn (RsvpSource|string|null $value) => $value instanceof RsvpSource ? $value->value : $value,
    );
}
```

An unreadable source means "we do not know where this came from", which is a representable state — not a reason to break the page.
