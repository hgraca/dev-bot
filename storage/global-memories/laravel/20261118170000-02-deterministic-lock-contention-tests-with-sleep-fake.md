---
date: 2026-11-18
keywords: ["laravel", "Cache::lock", "Sleep::fake", "whenFakingSleep", "block"]
aliases: ["concurrency test", "parallel requests test", "LockTimeoutException test"]
trigger-on: ["laravel-cache-lock", "double-checked-locking"]
---

## Test Cache::lock()->block() contention deterministically with Sleep::fake + whenFakingSleep

`Lock::block()` polls `acquire()` and waits with `Sleep::usleep()`, measuring the timeout with `Carbon::now()`. In a test, hold the lock under another owner (`Cache::lock($key, 0, 'other')->acquire()` — TTL 0 never expires on the array store), call `Sleep::fake(syncWithCarbon: true)` so waits are instant but advance Carbon, and use `Sleep::whenFakingSleep(fn () => ...)` to simulate the other request finishing while you wait: write the row or the negative-cache key, then `Cache::restoreLock($key, 'other')->release()`. The code under test then acquires the lock and its re-check must find what the "other request" stored — mock the external API with `->never()` to prove no second call. Without the callback, the same setup proves the timeout path (`expectException(LockTimeoutException::class)`). Fiber-based "parallel" tests never suspend, so they run sequentially and prove nothing. Laravel resets the Sleep fake in teardown.
