---
date: 2026-11-30
keywords: ["php", "composer", "installed-json", "vendor"]
aliases: ["installed.json split brain", "composer reinstall"]
---

## `composer install` is a no-op when `installed.json` claims packages that are missing from disk

Composer decides whether there is anything to do by comparing the lock's `content-hash` against `vendor/composer/installed.json` — it never verifies that each listed package's directory actually exists. So a tree can sit in a split-brain state where `installed.json` lists `symfony/polyfill-deepclone v1.43.2` while `vendor/symfony/polyfill-deepclone/` is absent, and `composer install` answers "nothing to install" instead of repairing it. Every PHP process then fatals on the autoloader at `autoload_files.php`'s `require …/polyfill-deepclone/bootstrap.php`, which surfaces as "Could not scan for classes inside …/Resources/stubs" plus a fatal in `AutoloadGenerator.php` — nowhere near composer the dependency. This is easy to reach with a hard-linked `vendor/` across git worktrees: one worktree runs an install, the package directories are created only there, while the shared `installed.json` records them for every tree; removing that worktree leaves the rest claiming packages nobody has. Detect it by listing `installed.json`'s packages against `ls vendor/<vendor>/`, not by trusting composer's exit code. Repair with `composer reinstall <vendor>/<pkg> …` (composer 2.4+), which re-fetches just those from the lock; `rm -rf vendor && composer install` also works but is far heavier. On a hard-linked tree the guard blocks `rm -rf`, so `mv vendor vendor.stale` and let the project's install target rebuild it.
