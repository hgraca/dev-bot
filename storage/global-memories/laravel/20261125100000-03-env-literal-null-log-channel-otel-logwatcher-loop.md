---
date: 2026-11-25
keywords: ["laravel", "LOG_CHANNEL", "env null", "LogManager", "LogWatcher"]
aliases: ["Log [] is not defined", "emergency logger loop", "Allowed memory size exhausted LineFormatter"]
---

## LOG_CHANNEL=null becomes PHP null and can loop the emergency logger until memory runs out

Laravel's `Env` maps the literal strings `null` and `(null)` to PHP null, so `'default' => env('LOG_CHANNEL', 'stack')` yields null for `LOG_CHANNEL=null` instead of selecting the `'null'` channel. `LogManager` only falls back to `'null'` when `runningUnitTests()` is true, i.e. `APP_ENV=testing` — not for a custom test env such as `APP_ENV=phpunit`. Any log then throws `Log [] is not defined`, falls back to the emergency logger (wired to the event dispatcher), and the OpenTelemetry Laravel `LogWatcher` listener on `MessageLogged` re-resolves the null default channel, so each log recurses until `LineFormatter` exhausts memory ("Premature end of PHP process" in PHPUnit). Xdebug's `max_nesting_level` and disabled OTel instrumentation hid it on PHP 8.4; a PHP 8.5 image without Xdebug exposed it. Fix: `'default' => env('LOG_CHANNEL', 'stack') ?? 'null'`, covered by a config test over unset / named / null / (null).
