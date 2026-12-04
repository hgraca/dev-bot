---
date: 2026-12-04
keywords: ["php", "composer", "dependency-bump", "with-all-dependencies"]
aliases: ["composer -W", "composer update collateral upgrades"]
trigger-on: ["composer-update"]
---

## `composer update … -W` pulls unrelated upgrades into a dependency bump

`-W` (`--with-all-dependencies`) lets Composer change packages other than the ones named, so bumping two packages resolved `laravel/framework` 13.31 → 13.45 plus ~57 other versions in one repository, and the branch then failed PHPStan with 33 errors and a test runner that no longer accepted a `--processes` option — none of it caused by the two packages under change. Target exactly what you mean (`composer update vendor/a vendor/b`), which still moves their transitive dependencies as far as the constraints require. If Composer refuses that, the blocker is a real constraint — typically a sibling package pinning the old version, which has to be released before the dependent can move — not a reason to widen the blast radius.
