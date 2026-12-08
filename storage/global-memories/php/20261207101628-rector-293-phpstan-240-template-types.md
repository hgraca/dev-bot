---
date: 2026-12-07
keywords: ["php", "rector", "phpstan", "phpdoc-parser", "templateTypes"]
aliases: ["TypeAliasTagValueNode", "Undefined property templateTypes", "rector 2.9.2 broken"]
trigger-on: ["composer-bump-rector", "rector-static-analysis"]
---

## Rector 2.9.2 with PHPStan 2.4.0 crashes on every file

Rector 2.9.2 requires `phpstan/phpstan ^2.3.5`, so a bump resolves PHPStan 2.4.0, whose `PhpDocNodeResolver::resolveTypeAliasTags()` reads `TypeAliasTagValueNode::$templateTypes` — a property added to `phpstan/phpdoc-parser` only in **2.6.0**. Rector 2.9.2 bundles its own `phpdoc-parser` 2.4.1, which wins the autoloader and lacks the property, so every file fails with `Undefined property: PHPStan\PhpDocParser\Ast\PhpDoc\TypeAliasTagValueNode::$templateTypes ... On line: 425` and the rector check exits 1 without listing findings. The message names PHPStan's line number, not your code, so it reads like a source error — it is not. Upstream: rectorphp/rector#9986, fixed by rector-src#9168 ("Bump phpstan/phpdoc-parser to ^2.6 to match PHPStan 2.4") and released in **rector 2.9.3** on 2026-12-04. Fix by bumping to `rector/rector:^2.9.3` (its composer.json then requires `phpstan/phpstan ^2.4` and ships `phpdoc-parser ^2.6`); the alternative workaround is pinning `phpstan/phpstan <2.4`. Reproduce before and after with the rector dry-run alone — it fails or passes in seconds, no need to run the whole static suite.
