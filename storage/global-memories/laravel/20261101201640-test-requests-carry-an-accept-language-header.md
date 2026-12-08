---
date: 2026-11-01
keywords: ["laravel", "php", "accept-language", "locale", "testing", "symfony"]
trigger-on: ["locale-negotiation", "accept-language-testing"]
---

## Test requests carry `Accept-Language: en-us,en`, and a missing header yields `'en'`

When a page negotiates its language from the browser, tests stop behaving like a browser that says nothing:

- Laravel's test client builds requests through `Request::create()`, which **sets a default `Accept-Language: en-us,en;q=0.5`**. So a "default locale" test actually exercises the English branch.
- `Request::getPreferredLanguage($locales)` with **no** header returns `'en'`, not `$locales[0]` — do not use it as a silent default.

What works:

- Parse the header yourself and only honour a language the browser actually names, defaulting to the app's language otherwise:

```php
foreach ($request->getLanguages() as $language) {
    if (strtolower(substr($language, 0, 2)) === 'es') {
        return 'es';
    }
}

return 'nl';
```

- `getLanguages()` returns `[]` for an empty header, so a test can prove the silent case with `$this->withHeader('Accept-Language', '')`.
- Any locale negotiation reachable from an **error view** must tolerate a request with no session: an unmatched route never passes through the `web` group, and `$request->session()` throws `Session store not set on request` — guard with `$request->hasSession()`.
