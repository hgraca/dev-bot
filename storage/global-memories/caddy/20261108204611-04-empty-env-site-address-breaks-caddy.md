---
date: 2026-11-08
keywords: ["caddy", "env", "site address", "startup"]
aliases: ["{$VAR:default} empty", "Caddy refuses to start", "blank site address"]
trigger-on: ["caddy-config", "compose-env"]
---

## A site address built from a set-but-empty variable stops Caddy starting

`{$VAR:default}` substitutes the default only when the variable is **unset**. An empty string is a value, so the address list becomes `example.com, ` — an invalid site address, and Caddy exits instead of serving. With `docker compose` this is easy to hit, because `environment: { VAR: ${VAR:-} }` always passes the variable, and it passes it empty.

Observed on a production cutover: blanking `LEGACY_DOMAIN=` in `.env.production` to stop serving an old domain took the whole site down — Caddy never bound port 443, and the container still reported `Up` because restart policy kept cycling it inside the poll window.

Rules: never make a site address conditional on a variable that can be empty; if a variable must be optional, keep a harmless non-empty default (`localhost`) and document that the two values must differ, since two blocks for one address is also a fatal ambiguity. Validate with `docker run --rm -e APP_DOMAIN=… -v ./Caddyfile:/etc/caddy/Caddyfile:ro caddy:2-alpine caddy validate --adapter caddyfile`.
