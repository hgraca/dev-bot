---
date: 2026-11-18
keywords: ["devbot", "format-json", "composer.json", "composer require"]
aliases: ["json formatter whole-file rewrite", "4-space to 2-space"]
---

## The format-json hook rewrites composer.json from 4 to 2 spaces — add packages with `composer require` instead

Editing one line of `composer.json` with the Edit tool triggers devbot's `format-json` hook, which reindents the whole file from composer's 4-space style to 2 spaces and collapses short arrays — a one-line change became a 161-line diff (flight-service, 2026-11-18). Revert with `git checkout -- composer.json` and add the entry with `composer require "ext-redis:*" --no-install --no-scripts` inside the container: composer writes it in its own format (respecting `sort-packages`) and the hook never runs. `--no-install` also keeps a hard-linked `vendor/` (devbot worktrees) untouched. The PHP rules annex already mandates `composer require` over hand-editing; this hook is a second reason.
