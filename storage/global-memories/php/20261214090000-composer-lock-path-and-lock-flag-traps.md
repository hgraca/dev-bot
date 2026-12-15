---
date: 2026-12-14
keywords: ["php", "composer", "lock", "path-repository"]
---

## Two Composer lock traps when bumping a single dependency

- **A `path` repository takes its lock `version` from the current git branch.** A `{"type":"path"}` dependency's lock entry records `dev-<branch>`; running `composer update` while checked out on a feature branch rewrites it to that branch, which breaks once the branch is merged and deleted. Rewrite the lock's `version` back to the base ref (e.g. `dev-main`) before committing.
- **`composer update --lock` re-resolves branch packages** (e.g. a `dev-master` advisories package), so it can fail a version conflict or move the reference even though it is meant only to refresh the lock hash. When the dependency is already in the lock and only `content-hash` must change, compute it with Composer's own function instead of re-resolving — `php -r 'require "phar://composer.phar/vendor/autoload.php"; echo \Composer\Package\Locker::getContentHash(file_get_contents("composer.json"));'` — and patch the lock's `content-hash`. Reproduce a known-good lock's hash first to confirm the method.
