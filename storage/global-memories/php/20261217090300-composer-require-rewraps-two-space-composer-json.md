---
date: 2026-12-17
keywords: ["php", "composer", "composer-json", "formatting", "lock"]
trigger-on: ["composer-require", "composer-json-format"]
---

## `composer require` rewrites a non-canonical composer.json

Running `composer require` on a `composer.json` that keeps another style (e.g. a framework skeleton with 2-space indent and multi-line arrays) makes Composer rewrite the entire file in its canonical 4-space form and collapse arrays onto single lines, so the commit carries a large formatting diff alongside the dependency change. The lock's `content-hash` covers the parsed content, not formatting, so restoring the original indentation keeps the lock valid: take the pre-change file, apply only the semantic edits (constraint and extra flags), run `composer validate`, and commit that instead of the rewrapped file.
