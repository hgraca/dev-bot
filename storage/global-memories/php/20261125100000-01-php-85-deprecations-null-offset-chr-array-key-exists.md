---
date: 2026-11-25
keywords: ["php", "php 8.5", "deprecation", "null array offset", "chr"]
aliases: ["Using null as an array offset is deprecated", "array_key_exists null"]
trigger-on: ["php-85-upgrade"]
---

## PHP 8.5 deprecates null array offsets, array_key_exists(null) and chr() outside 0..255

PHP 8.5 emits `Deprecated: Using null as an array offset is deprecated, use an empty string instead` on every read, write and `isset()` with a null key, deprecates `array_key_exists(null, ...)`, and deprecates `chr()` with a value outside 0..255 ("constrained using % 256"). Behaviour is unchanged (a null key still means `''`, chr still wraps), so tests rarely catch it and `php -l` never does; PHPStan does once the project requires `php ^8.5` ("Possibly invalid array key type X|null", "chr expects int<0,255>"). Fix by spelling the old coercion out (`$a[$key ?? '']`) where null keys were grouped, guarding `$key !== null` before lookups, `is_string()/is_int()` before `array_key_exists` on mixed keys, and `mb_chr()` or an explicit range for chr. Rector's `ArrayKeyExistsNullToEmptyStringRector` casts `(string) $key`, which PHPStan rejects on `mixed` ("Cannot cast mixed to string") — prefer a type guard there.
