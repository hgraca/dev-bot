---
date: 2026-11-30
keywords: ["laravel", "serializesmodels", "queued-mailable", "promoted-property", "reply-to"]
trigger-on: ["queued-mailable-payload-change", "laravel-constructor-promotion"]
---

## A promoted constructor property has no default, so an older queued payload leaves it uninitialised

`Illuminate\Queue\SerializesModels::__serialize()` skips a property only when `hasDefaultValue()` is true **and** the value equals that default. A constructor-_promoted_ parameter reports `hasDefaultValue() === false`, so it is always written into the payload — and a job serialised _before_ the property existed carries no key for it. `__unserialize()` sets only the keys it finds, so the property stays **uninitialised**, and the first read throws `Typed property ... must not be accessed before initialization` inside the worker: retried three times, then lost. Declare the property on the class with an initialiser (`public ?string $replyTo = null;`) and assign it from a non-promoted constructor parameter in the body — then an old payload keeps the default. `readonly` cannot be used, because a readonly property may not have a default. Prove it with a test that strips the key out of a real `serialize()` blob (and decrements the payload's property count) before `unserialize`, rather than asserting the shape in prose.
