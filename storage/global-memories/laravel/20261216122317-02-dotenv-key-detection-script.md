---
date: 2026-12-16
keywords: ["laravel", "dotenv", "env", "shell", "grep"]
trigger-on: ["env-file-sync", "dotenv-key-detection"]
---

## Dotenv accepts whitespace and `export` prefixes — env-sync scripts must too

A shell script that decides whether a key is already defined in an env file by testing
`grep -q "^${key}="` misses valid dotenv assignments such as `  KEY=value`, `KEY = value` and
`export KEY=value`. Dotenv's parser accepts optional leading whitespace, an optional `export`
prefix and optional whitespace around `=`, and when a key appears twice the later assignment can
override the earlier one — so appending a template value for a key that is already defined
silently replaces a local credential on the next load. Match existing keys with
`grep -qE "^[[:space:]]*(export[[:space:]]+)?${key}[[:space:]]*="`, ignore blank and `#` comment
lines, keep existing values untouched, and append only genuinely missing keys.
