---
date: 2026-12-11
keywords: ["php", "composer", "content-hash", "composer.lock"]
aliases: ["lock file is not up to date", "composer update --lock", "extra invalidates lock"]
---

## Editing `composer.json` `extra` invalidates the lock's `content-hash`, even with no package change

Composer's `content-hash` covers `name`, `version`, `require`, `require-dev`, `conflict`, `replace`,
`provide`, `minimum-stability`, `prefer-stable`, `repositories` and `extra` — so adding or flipping a
tooling flag under `extra` makes an otherwise untouched `composer.lock` stale, and `composer validate`
reports the lock as out of date. Refresh it with `composer update --lock --no-install --no-plugins
--no-scripts` and commit the lock beside the config edit; only the hash line changes. Where resolution
cannot run (advisory blocking, or extensions missing on the host), the hash can be recomputed without
resolving: `Composer\Package\Locker::getContentHash()` is static, and `md5(json_encode($relevant, 0))`
over the same key set reproduces it byte-for-byte. Verify with `composer validate` either way.
