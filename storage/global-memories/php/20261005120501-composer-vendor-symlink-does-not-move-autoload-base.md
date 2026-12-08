---
date: 2026-10-05
keywords: ["php", "composer", "autoload", "symlink", "worktree"]
---

## Symlinking vendor/ does not move Composer's autoload base

A fresh git worktree with no `vendor/` will not run the parent checkout's tests against the worktree's own PHP source if `vendor` is a symlink to the parent's. Composer computes `$baseDir = dirname($vendorDir)` from `__DIR__`, and PHP resolves `__FILE__`/`__DIR__` through symlinks — so the autoloader still maps `App\`/`Tests\` to the parent checkout's `app/` and `tests/`. The symlink looks like it works (`vendor/autoload.php` loads, tests run, green) while silently testing the wrong tree; worktree edits to PHP source are invisible. Verify by reflecting a class: `(new ReflectionClass('App\\Models\\X'))->getFileName()` must show the worktree path.

Give the worktree a real `vendor/` instead. `composer install` works but is slow; a hardlink copy is near-instant and lands real files at the worktree path, so `__DIR__` resolves there: `cp -al vendor <worktree>/vendor` (~30s for ~300 MB). Hardlinking shares inodes with the parent, but a later `composer install` unlinks and recreates, so the parent copy is not mutated.

For container setups, an **absolute** symlink is also wrong — the host path is not mounted inside the container, so it dangles; a relative symlink resolves inside the container but the `__DIR__` problem above still applies.
