---
date: 2026-11-30
keywords: ["laravel", "aftercommit", "transactions", "observer"]
trigger-on: ["db-aftercommit-no-transaction", "aftercommit-fallback"]
---

## `DB::afterCommit()` executes the callback immediately when no transaction is open

A review claimed that wrapping a dispatch in `DB::afterCommit()` "loses" the work for callers that run outside a transaction. It does not: `Connection::afterCommit()` (`Concerns/ManagesTransactions.php`) hands the callback to `DatabaseTransactionsManager::addCallback()`, whose final statement is a bare `$callback()` when `callbackApplicableTransactions()` is empty — so with no transaction it runs synchronously, and with one it is retained until commit. The same holds for Eloquent observers: `HasEvents::registerObserver()` stores a `"Class@event"` string, `Dispatcher::createClassListener()` resolves the instance, and `handlerShouldBeDispatchedAfterDatabaseTransactions()` reads `$listener->afterCommit` **or** `instanceof ShouldHandleEventsAfterCommit` — so `public bool $afterCommit = true` on an observer is honoured, and only `creating|updating|saving|deleting|restoring|forceDeleting` are excluded from deferral. Read the framework source in `vendor/` before accepting a claim about these internals; the audit trail is three call sites long.
