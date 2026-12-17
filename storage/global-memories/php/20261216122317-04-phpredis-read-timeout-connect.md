---
date: 2026-12-16
keywords: ["php", "phpredis", "redis", "timeout", "auth"]
trigger-on: ["phpredis-connect", "redis-health-check"]
---

## phpredis `connect()` timeout bounds only the connect — set the read timeout after it

`Redis::connect($host, $port, $timeout)` limits only connection establishment. The read timeout
(`OPT_READ_TIMEOUT`) defaults to `0.0`, which means a `PING()` or command against a silent TCP
peer blocks until PHP's `default_socket_timeout` (60 s) or forever on a hung socket. Setting
`Redis::OPT_READ_TIMEOUT` **before** `connect()` is overwritten by `connect()`'s own default
`read_timeout = 0`; pass the read timeout as the 6th `connect()` argument (or set the option
after connecting). Also check `auth()`'s boolean return in addition to catching
`RedisException`, and note `auth(['default', $password])` can return true on a default-user
passwordless server where the single-argument `auth($password)` throws — test credential
failure without a username to exercise the real rejection path.
