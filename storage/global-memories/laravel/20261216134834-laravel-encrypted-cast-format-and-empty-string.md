---
date: 2026-12-16
keywords: ["laravel", "encrypted-cast", "decryptString", "empty-string", "nullable"]
aliases: ["Crypt::encrypt serialize", "payload is invalid", "DecryptException empty string"]
---

## Laravel's encrypted cast is not serialized, and an empty string breaks it

Laravel's built-in `encrypted` Eloquent cast reads and writes with `decrypt($value, false)` / `encrypt($value, false)` — the same as `Crypt::decryptString()` / `Crypt::encryptString()`. A custom cast written to replace it must use those: `Crypt::decrypt()` / `Crypt::encrypt()` default to serialize=true, so they call `unserialize()` on existing non-serialized ciphertext (`unserialize(): Error at offset 0` → ErrorException) and write payloads the built-in cast cannot read back. Pin the stored format in a test by planting a row with `Crypt::encryptString()` past the model and asserting the read.

A nullable encrypted column that holds `''` instead of NULL makes the cast throw `DecryptException: The payload is invalid` on read (`''` is not null, so the cast tries to decrypt it). Guard the cast (treat `''` as null on get and set), backfill `''` → NULL in a migration, and make SQL predicates that check presence exclude `''` too (`whereNotNull` alone lets `''` pass, and a unique nullable index lets two `''` rows collide). Legacy rows seeded outside the application are where `''` comes from.
