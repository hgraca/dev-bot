---
date: 2026-12-01
keywords: ["php", "composer", "rector", "phpstan", "larastan"]
aliases: ["dependency cascade", "with-all-dependencies", "analysis stack"]
trigger-on: ["composer-require", "rector-upgrade", "phpstan-upgrade"]
---

## `composer require -W` drags the analysis stack, and a library's over-strict constraint is what starts it

`composer require <pkg> -W` re-evaluates the whole graph, so bumping one package can move `rector`, then `phpstan`, then break `larastan` — each of which looks like a code failure and is not. Two concrete shapes from a real upgrade: `rector` 2.8 requires `phpstan ^2.3.5`, and `larastan v3.9.6` calls `FunctionCallParametersCheck::check()` with a signature phpstan 2.3 no longer accepts (`Internal error: Too few arguments … 21 passed, at least 25 expected`) — reported as a PHPStan internal error on an unrelated file, which reads like a code defect. Separately, `roave/security-advisories` is a metapackage of `conflict` rules, so it only bites when the graph is re-evaluated: a locked vulnerable version installs fine and blocks the *next* update, which is why "install works, update fails" points at the advisory gate rather than at your change.

The root fix is usually one level up: the package that *forced* the upgrade. A library pinning a tool newer than its own code needs (e.g. `rector ^2.5` when every shipped config works on 2.1) makes every consumer take a migration it never asked for. Verify by reading what the library actually calls, then lower its constraint — the consumer's bump becomes a lock change instead of a 70-file rewrite plus an analysis-stack upgrade. Diagnostic sequence that worked: check the requirement chain with `composer why`/the conflict output, read the *real* error beneath the noise (`Could not process … due to: …` names the class and constructor), and test each layer independently — a vendor directory is not reverted by `git stash`, so stash-based "does it fail on main?" tests are invalid unless `vendor/` is reinstalled too. For a library, also consider shipping no `composer.lock` at all: a committed lock pins its CI to one resolution and hides exactly the constraint problem the relaxation fixes.
