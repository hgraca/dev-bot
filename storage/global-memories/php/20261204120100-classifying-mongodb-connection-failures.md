---
date: 2026-12-04
keywords: ["php", "mongodb", "exception", "retry", "503"]
trigger-on: ["mongodb-outage-handling", "dependency-unavailable-503"]
---

## `ConnectionTimeoutException` covers several causes — classify by message before returning a retryable 503

In ext-mongodb every one of these arrives as `MongoDB\Driver\Exception\ConnectionTimeoutException`, a subclass of `ConnectionException`: a server-selection failure (`No suitable servers found (\`serverSelectionTryOnce\` set): [...]`or`No servers yet eligible for rescan`), a socket error *during* an operation, a TLS/certificate failure (the message still begins `No suitable servers found`), and an unresolvable host (`example.invalid`also reports`No suitable servers found`). Class matching alone therefore cannot separate a transient outage from a permanent misconfiguration, and a map-everything rule will advertise a retry for a certificate or hostname problem that needs a human. Classify on the message: treat selection-failure text as transient, but exclude permanent markers (`certificate`, `SSL`, `TLS`, `handshake`, `name or service not known`, `nodename nor servname`, `no address associated`) and any message that is not a selection failure. Then, critically, never attach `Retry-After`to a non-idempotent request: a POST that may already have committed (a booking created before a later read failed) will be replayed by a client that honours the hint. Gate the retry hint on a safe method, and walk`getPrevious()`so a wrapped driver error (a`QueryException`) is still recognised.
