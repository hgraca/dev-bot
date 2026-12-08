---
date: 2026-11-04
keywords: ["laravel", "translation", "placeholders", "__"]
---

## Laravel's `__()` replaces `:name` placeholders, not `{braces}`

`__('some.translation.key', ['ceremony' => '14:30'], $locale)` only substitutes colon placeholders
(`:ceremony`). A string written with `{ceremony}` — the convention this project's browser-side
`fill()` helper uses for inlined dictionaries — comes back **unchanged**, so the composed event
description silently lost both times (and the test failed on a phrase that was never rendered).

If the same string must serve both worlds, keep `{braces}` in the lang file and replace server-side:

```php
$times = str_replace(['{ceremony}', '{dinner}'], [$ceremony, $dinner], (string) __('some.translation.key', [], $locale));
```

Use `:name` only where the string is consumed by Laravel alone. Passing `$locale` as the third
argument is correct for per-language payloads (a calendar link generated in three languages); do not
mutate `app()->setLocale()` inside a view to achieve it.
