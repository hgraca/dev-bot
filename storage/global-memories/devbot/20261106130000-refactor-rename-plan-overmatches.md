---
date: 2026-11-06
keywords: ["devbot", "refactor", "rename", "rector"]
aliases: ["refactor tool overmatches", "rename plan includes unrelated files"]
---

## `devbot tool refactor rename` can plan changes in files that never reference the symbol

A class rename (`--kind class --from GuestNameTokens --to SearchTokens`) on a class referenced by 5 files produced a dry-run plan touching 19, including `app/Presentation/Api/routes.php`, `tests/TestCase.php` and `app/Http/Controllers/Request/ListRequestsController.php` — each of which `rg -c GuestNameTokens` confirmed contains zero occurrences. Applying it would have edited unrelated files.

Treat the plan's file list as untrusted output: `rg -c "<old-name>" <file>` each entry before `--apply`, and skip the rename (or do it by hand with an `rg` sweep and the test suite) when the list contains files that do not mention the symbol. The dry run exits 0 either way, so the file count alone is not a quality signal.
