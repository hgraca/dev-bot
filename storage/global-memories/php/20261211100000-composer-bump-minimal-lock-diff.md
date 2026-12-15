---
date: 2026-12-11
keywords: ["php", "composer", "lock", "bump"]
aliases: ["composer require re-resolves", "minimal lock diff", "dependency bump churn"]
---

## Bump one composer package with `composer update <pkg> --no-install`, not `composer require`

`composer require vendor/pkg:^X.Y` re-resolves and re-serialises the entire `composer.lock`: a
dev-dependency bump that should touch eight lines rewrote 7 348 lines in one consumer, because that
lock had been written by a different composer version and the current one reformats every entry.

The minimal-diff recipe, which keeps a bump reviewable:

```bash
# 1. edit the constraint by hand (composer.json)
sed -i 's|"vendor/pkg": "\^1.2"|"vendor/pkg": "^1.3"|' composer.json
# 2. let composer update only that package, without installing
composer update vendor/pkg --no-install --no-plugins --no-scripts --ignore-platform-reqs
```

`--no-plugins` matters when the package being bumped has its own composer plugin: without it the
*old* plugin runs on `post-update-cmd` and rewrites the files the bump was meant to change.
`--no-scripts` is needed when the root package declares scripts (`artisan package:discover` fails on
`--no-install` because `vendor/autoload.php` is absent). `--ignore-platform-reqs` lets the bump run in
an image that lacks the project's extensions; the lock records versions, and CI installs with the real
platform.

Check the result with `git diff --stat`: a bump that touches more than the one package entry and the
`content-hash` was re-resolved, not updated.
