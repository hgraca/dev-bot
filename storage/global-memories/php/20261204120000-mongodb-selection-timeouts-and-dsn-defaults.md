---
date: 2026-12-04
keywords:
  ["php", "mongodb", "dsn", "serverSelectionTryOnce", "connectTimeoutMS"]
trigger-on: ["mongodb-dsn-tuning", "mongodb-connection-timeout"]
---

## In ext-mongodb, `serverSelectionTryOnce` is already true, so `serverSelectionTimeoutMS` is inert

The PHP driver's defaults (verified on php.net for ext-mongodb 2.x) are: `serverSelectionTryOnce` **true**, `serverSelectionTimeoutMS` 30000, `connectTimeoutMS` 10000, `retryWrites` **true**, `socketTimeoutMS` 300000. With `serverSelectionTryOnce` true the driver "scans the deployment exactly once… then either selects a server or raises an error", so `serverSelectionTimeoutMS` is never consulted — setting it alone changes nothing. The wait you actually observe during an Atlas outage is the scan's per-host hello, bounded by `connectTimeoutMS`: a 20 s stall is two hosts at the 10 s default. Appending `connectTimeoutMS=2000` is therefore the knob that shortens a stalled request, while `serverSelectionTimeoutMS` only takes effect if `serverSelectionTryOnce=false` is set too. `retryWrites=true` and `w=majority` are already the driver and Atlas defaults, so a DSN carrying only those sets nothing. `maxPoolSize` is meaningless because the PHP extension implements no connection pooling, and `socketTimeoutMS` is global to every operation (5 min) so lowering it to bound one endpoint also bounds long jobs.
