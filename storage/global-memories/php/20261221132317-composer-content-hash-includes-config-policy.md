---
date: 2026-12-21
keywords: ["php", "composer", "content-hash", "config.policy"]
aliases: ["composer lock hash", "lock content-hash"]
trigger-on: ["composer-lock-content-hash"]
---

## Composer's lock content-hash also covers `config.policy`

`Composer\Package\Locker::getContentHash()` (Composer 2.11, `plugin-api-version` 2.11.0) projects `composer.json` down to `name`, `version`, `require`, `require-dev`, `conflict`, `replace`, `provide`, `minimum-stability`, `prefer-stable`, `repositories`, `extra`, plus `config.platform` **and `config.policy`** when present, `ksort`s the top level, then returns `md5(JsonFile::encode($relevantContent, 0))` — plain `json_encode` with `/` escaped as `\/`, non-ASCII as `\uXXXX`, no spaces. Recomputing a lock hash offline while omitting `config.policy` produces a different md5 from the one the existing lock carries, so an edited lock fails `composer validate` even though the diff looks right. Include `config.policy` in the projection and verify the algorithm against the unmodified lock's own `content-hash` before trusting a recomputed one.
