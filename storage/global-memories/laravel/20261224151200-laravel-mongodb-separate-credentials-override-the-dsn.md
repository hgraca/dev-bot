---
date: 2026-12-24
keywords: ["laravel", "mongodb", "laravel-mongodb", "dsn"]
---

## laravel-mongodb: separate credentials override the DSN, and empty counts as unset

In the `mongodb/laravel-mongodb` package, the `dsn` config key is used only when non-empty, and
`username`/`password` are passed as URI options _after_ the URI is parsed — non-empty
`username`/`password` keys therefore override the credentials embedded in the DSN. Empty values count
as unset throughout the connection config. When rewriting or validating a DSN, expect that override:
a template carrying both a DSN and a stale `username`/`password` pair authenticates as the stale pair,
and the DSN's userinfo is percent-encoded while the separate keys are literal (decode before
comparing).
