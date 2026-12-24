---
date: 2026-12-24
keywords: ['mariadb', 'prisma', 'performance_schema', 'prepared-statements', 'transaction']
trigger-on: ['prisma-mariadb-transactions', 'statement-com-execute', 'empty-transactions']
---

## Finding who opens a transaction, and how many statements it carries, in a Prisma 7 + @prisma/adapter-mariadb app

Prisma 7 with `@prisma/adapter-mariadb` sends every query as a prepared statement (`prepareCacheLength: 0`
→ `Prepare` + `Execute` + `Close stmt`), so MariaDB files them as `statement/com/*` events, **not**
`statement/sql/insert|select|…`. A per-thread `performance_schema.events_statements_summary_by_thread_by_event_name`
showing `statement/sql/insert = 0` beside 270k `statement/sql/begin` is therefore not "empty transactions":
count `statement/com/Execute ÷ statement/sql/begin` to get statements-per-transaction (a plain `BEGIN`/`COMMIT`
pair is text protocol and does appear under `statement/sql/*`). `events_statements_history_long` gives the
per-thread sequence (`Prepare`, `Execute`, `Close stmt`, `Ping`…) but `SQL_TEXT` is **empty for
`statement/com/Prepare`**, so the history ring yields shape, never SQL — for SQL text use the driver's own
logger (`logger.query` in the mariadb `PoolConfig`, which logs Prepare/Execute with SQL) or the server
general log. On the Prisma side `BEGIN` can only come from the adapter's `startTransaction()`, reached from
`$transaction` (interactive and array forms) or from the JS client's own transaction for a multi-query batch
— so if no app code calls `$transaction`, the caller is a runtime path or a stale build. To name the caller,
patch the adapter: `new PrismaMariaDb(cfg)` is a **factory**, so wrap the object `factory.connect()` resolves
to and log `new Error().stack` in its `startTransaction()` — patching the factory itself does nothing
(`factory.startTransaction` is undefined).
