---
date: 2026-12-07
keywords: ["composer", "git", "rebase", "pull-request"]
aliases: ["composer.lock conflict", "dependency bump conflict", "regenerate the lock"]
trigger-on: ["composer-lock-conflict", "dependency-bump-pr"]
---

## A conflicted `composer.lock` on a dependency bump is regenerated, never merged

When a one-package bump PR (constraint plus lock) goes stale, the conflict lands in `composer.json` and `composer.lock` because another merge touched the same files, and hand-merging the lock produces a diff that silently includes or drops unrelated packages. Resolve it by rebuilding the branch instead: `git rebase --abort`, `git reset --hard origin/<default>`, re-apply only the constraint in `composer.json`, run `composer update <vendor>/<pkg> --no-interaction` inside the project container, then commit once. The result is a single commit whose lock diff is exactly that package — verify with a package/version diff against `origin/<default>:composer.lock` — instead of two stacked bump commits with an unreadable merge in the middle.
