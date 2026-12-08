---
date: 2026-11-02
keywords: ["php", "composer", "worktree", "autoload", "vendor"]
aliases: ["symlink vendor", "git worktree tests", "composer baseDir"]
trigger-on: ["git-worktree-testing", "composer-vendor-in-secondary-checkout"]
---

## A symlinked `vendor/` in a second checkout runs the first checkout's code

`vendor/composer/autoload_psr4.php` derives `$vendorDir = dirname(__DIR__)` and `$baseDir = dirname($vendorDir)`. Symfony/Composer resolve `__DIR__` through symlinks, so when `vendor` is a symlink into a worktree, `$baseDir` is the checkout that owns the real `vendor`. Every `App\…` class then loads from that checkout, while a test file passed by explicit path loads from the worktree — tests whose stack traces and failures belong to a different branch than the one under edit. In this repo that looked like four failing hotel-update tests for a change that was correct.

Hard-link the directory instead (`cp -al <primary>/vendor <worktree>/vendor` on the host). `__DIR__` then resolves inside the worktree and `$baseDir` is correct, while the files still share inodes with the primary copy.

Do the hard-link copy from the host, not inside the container: when the primary `vendor` is a different mount from the worktree path (Docker Desktop bind mounts), `cp -al` fails with `Input/output error` / `Operation not permitted` because hard links cannot cross devices.
