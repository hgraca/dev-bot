---
date: 2026-12-16
keywords: ["laravel", "reverb", "websocket", "startup", "guard"]
trigger-on: ["laravel-reverb-startup"]
---

## `reverb:start` exits 0 silently when its event loop throws

Laravel Reverb's `Http\Server::start()` wraps `$loop->run()` in `try/catch (Throwable)` and only
calls `Log::error()`, so any exception raised inside a loop timer ends the loop and
`php artisan reverb:start` exits with status 0 — a supervisor (`restart: unless-stopped`, k8s
restartPolicy) then loops it with no visible log line. Two triggers: a periodic prune timer
throwing on an incomplete app config (for example a null `app_id`) and a Redis scaling
connection that fails after its 60 s retry window. Guard `reverb:start` at the
`Illuminate\Console\Events\CommandStarting` event before the server boots: validate every
app's key/secret/app_id from effective config, and when `reverb.servers.reverb.scaling.enabled`
is truthy resolve the Redis endpoint with `ConfigurationUrlParser` and probe connect + AUTH
(when a password is set) + PING with bounded connect and read timeouts (prefix `tls://` for a
`tls` driver). Fail with a `RuntimeException` naming the env variables (and noting cached
config: `php artisan config:clear`).
