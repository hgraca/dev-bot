---
date: 2026-12-21
keywords: ["php", "guzzle", "timeout", "config", "http-client"]
---

## Clamp env-overridable HTTP client timeouts to a positive minimum

Guzzle treats a timeout of 0 as "no timeout", so an environment-overridable value read as `(int) env('SERVICE_TIMEOUT', 5)` becomes unbounded when an operator sets it to 0 or a non-numeric string. When the request runs while a database row lock is held, that one setting holds the lock until the process's lock-wait timeout and blocks every writer for that row. Clamp both `connect_timeout` and `timeout` at the config source with `max(1, (int) env(...))`, matching the codebase's other bounded-client configs, and cover the request options in a test.
