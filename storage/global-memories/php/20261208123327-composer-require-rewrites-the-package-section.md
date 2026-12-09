---
date: 2026-12-07
keywords: ["php", "composer", "require-dev", "dependency-analyser"]
aliases: ["composer require moved dev dependency", "dev-dependency-in-prod"]
trigger-on: ["composer-require", "dependency-bump"]
---

## `composer require` rewrites a package's section, silently

`composer require vendor/pkg:^1.2` writes into `require` no matter where the package lived, so bumping a dev-only tool with it promotes it to a production dependency — and the lock follows, leaving nothing obviously wrong to read. Conversely `--dev` moves a production package into `require-dev`.

Bump with `--dev` when the package is already in `require-dev`, then confirm the diff puts the unchanged section line back as it was. A dependency analyser catches the mistake: `composer-dependency-analyser` reported `Error 'dev-dependency-in-prod' was ignored for package get-e/dev-tools, but it was never applied`, which is exactly the shape of it. The analyser runs inside `make static`, so a green `make fix` is not proof — `make static` is.
