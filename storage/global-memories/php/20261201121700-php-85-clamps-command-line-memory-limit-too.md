---
date: 2026-12-01
keywords: ["php", "max_memory_limit", "memory_limit", "cli-d", "paratest"]
aliases: ["-d memory_limit ignored", "Failed to set memory_limit", "memory limit downgraded"]
trigger-on: ["php-ini-memory-limit", "php-8-5-upgrade", "paratest-worker-memory"]
---

## PHP 8.5 clamps the command line too, not just `ini_set`

`max_memory_limit` does not only cap what the application may set at runtime — it also caps a `memory_limit` given on the command line. On PHP 8.5.13:

```
$ php -d max_memory_limit=2G -d memory_limit=4G -r 'echo ini_get("memory_limit");'
Warning: Failed to set memory_limit to 4294967296 bytes.
Setting to max_memory_limit instead (currently: 2147483648 bytes) in Unknown on line 0
2G
```

So a CI step or launcher that "raises" the limit with `-d memory_limit=4G` silently keeps the ceiling, and the only signal is a warning printed on line 0 that a wrapper (Paratest's `--passthru-php`, a process runner, a test harness) discards with the rest of the child's startup output. The failure then looks like a genuinely exhausted process at the clamped value, and every subsequent attempt to raise the limit has no effect — which reads as "the box is too small".

Two things to check before believing any memory story about a PHP 8.5 process: `ini_get('max_memory_limit')` in the process that actually writes the memory, and `get_cfg_var('memory_limit')` — they answer "what ceiling exists" and "what the ini asked for", and `-d` appears in neither. Raising the limit for real means setting both in the php.ini (`memory_limit` and `max_memory_limit=-1`), not adding `-d` to a command line.
