---
date: 2026-11-01
keywords: ["laravel", "JsonResponse", "expectsJson", "return-type"]
---

## A controller that answers JSON inside a RedirectResponse signature

A method declared `: RedirectResponse` that ends with

```php
if ($request->expectsJson()) {
    return response()->json(['guest_id' => $guest->id]);
}
```

is valid PHP until the JSON branch actually runs, then throws `TypeError: Return value must be of type RedirectResponse, Illuminate\Http\JsonResponse returned`. `expectsJson()` is true for `Accept: application/json`, which every `fetch` wrapper and `postJson()` test sets.

Feature tests hide it when they use `$this->post(...)`: that plain form request takes the redirect branch, so the JSON path never executes and the suite stays green while the browser fails.

Declare what the method actually returns (`RedirectResponse|JsonResponse`), and cover the scripted path with `postJson()` + `assertOk()` — that is the only test that exercises it.
