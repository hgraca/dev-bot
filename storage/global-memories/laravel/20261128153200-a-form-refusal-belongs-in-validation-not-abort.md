---
date: 2026-11-28
keywords: ["laravel", "inertia", "validation", "abort", "409"]
trigger-on: ["inertia-form-refusal", "abort-in-form-action"]
---

## A refusal about one input belongs in validation, not abort()

`abort(409, 'That address opted out')` from an Inertia form action does not show the message: Inertia renders the status's error page, replacing the whole screen the user was working in. The user sees "The server returned a 409 Conflict" and loses their context — the message passed to `abort()` never reaches them.

Anything that is a *fact about the submitted input* is a validation error: `throw ValidationException::withMessages(['email' => '…'])` redirects back with `errors.email`, which the page already renders under the field. Reserve `abort()` for genuine transport-level states (gone, forbidden, rate-limited) where replacing the screen is right — and note that even a 429 for "asked a moment ago" is better surfaced as a field message if the form has a slot for it.

Check the page before choosing: if it renders `<InputError message={errors.field} />`, validation is the intended channel.
