---
date: 2026-11-25
keywords: ["php", "composer", "roave/security-advisories", "composer audit", "update --lock"]
aliases: ["conflicts with php <8.4.28", "partial update blocked"]
---

## roave/security-advisories at dev-master blocks every composer update once the lock has advisories

With `roave/security-advisories: dev-master` required, its conflict rules cover the whole solution — every locked package and the running PHP version — so `composer update <one-package>` and even `composer update --lock` fail ("roave/security-advisories dev-master conflicts with grpc/grpc <1.84.1", "... conflicts with php <8.4.28") as soon as any locked package or the runtime gained an advisory. Nothing in the change being made is wrong. Run `composer audit --locked`, then update exactly the flagged packages with `-w` (their direct dependencies) and bump the runtime patch version; prefer this over `--ignore-platform-req`. Use plain `composer update <pkgs>` rather than `composer require -W`, which drags dozens of unrelated packages.
