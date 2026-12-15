---
date: 2026-12-10
keywords: ["php", "composer", "audit", "advisories", "cache"]
aliases: ["composer audit stale", "no security vulnerability advisories found", "clear-cache audit"]
---

## `composer audit` can report a clean lock from a stale advisory database

Composer caches the security-advisory list, so `composer audit --locked` can print "No security
vulnerability advisories found" for a lock that CI then fails on. Observed within one session:
local audit clean, CI's `Dependency audit` step red with five `guzzlehttp/guzzle` advisories
(`<7.17.4` and friends) published between the two runs.

Before trusting a clean audit on a dependency PR — and always when reconciling a red CI audit you
cannot reproduce — run `composer clear-cache` and audit again. `composer update <pkg>` also refreshes
what it touches, so its trailing "No security vulnerability advisories found" line is not evidence
about the rest of the lock.
