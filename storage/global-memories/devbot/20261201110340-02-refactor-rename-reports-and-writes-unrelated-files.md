---
date: 2026-12-01
keywords: ["devbot", "refactor", "rector", "rename", "collateral"]
aliases: ["refactor plan lists every file", "rector touches unrelated factories", "rename 186 files"]
trigger-on: ["devbot-refactor-rename"]
---

## `devbot tool refactor rename` reports — and can write — files the symbol never appears in

On a PHP repo the plan claims a class rename would touch every file Rector visited (186 files for a class referenced in three), listing generated gRPC classes and exceptions that do not mention it. Treat the count and file list as noise, not evidence: apply the rename, then read `git status` and keep only the intended files — the run also rewrites unrelated files (`database/factories/{Cityjet,Agent,Transporter,Trip/TripSituationTag}` and `ModelFactory` in one case), and `git checkout --` them before committing. The rename itself is still the right tool (it updated the declaration, both controllers and the docblocks correctly), and it leaves the old imports in place, so delete those by hand afterwards. A renamed class also keeps living in its old directory unless you `git mv` it and update the namespaces — the tool renames the symbol, not the PSR-4 layout.
