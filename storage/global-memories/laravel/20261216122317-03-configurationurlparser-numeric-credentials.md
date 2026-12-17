---
date: 2026-12-16
keywords: ["laravel", "redis", "url", "credentials", "php"]
trigger-on: ["redis-url-parsing", "configuration-url-parser"]
---

## Laravel `ConfigurationUrlParser` turns numeric URL credentials into int/float

`Illuminate\Support\ConfigurationUrlParser::parseConfiguration()` runs URL-decoded components
through `parseStringsToNativeTypes()`, so a numeric password or username in a connection URL such
as `redis://:12345@host:6379` comes back as an `int`, not a string. Code that reads the parsed
credentials with `is_string()` (or a strict string parameter) silently discards them and skips
AUTH, while the consumer that stringifies them still authenticates — the two disagree and the
probe passes or fails on the wrong config. Normalize scalar credentials (string/int/float) to
strings before using them. The parser is also the source of truth for the effective endpoint:
a URL without a port keeps the configured `port`, and `redis://`/`rediss://` map to driver
`tcp`/`tls` — resolve host, port and scheme through the same parser the consumer uses.
