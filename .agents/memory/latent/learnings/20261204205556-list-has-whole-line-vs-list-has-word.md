---
date: 2026-12-04
keywords: ["datasources", "_list_has", "_list_has_word", "membership", "shell"]
aliases: ["whole line vs word membership", "grep -Fqx membership"]
---

# `_list_has` is a whole-line test; a space-joined producer needs `_list_has_word`

`src/agentic/datasources/functions.sh` carries two membership helpers that look interchangeable and are not: `_list_has` is `grep -Fqx` (needle must equal one whole line) and `_list_has_word` is `grep -Fq -- " $needle "` (one word of a single space-separated line).

`_datasources_selected` prints a project's whole selection as ONE space-joined line. A guard written as `_list_has "$name" "$(_datasources_selected …)"` therefore never matches once a project selects two or more datasources — and matches by accident for exactly one, because the single value is the whole line. A failure gate built that way stays at 0 and the command reports success while a selected source is dead.

Seen 2026-12-04 in `reload.sh` (PR #302): the "only this project's own selection may fail the reload" guards used `_list_has`, so with two selected sidecars every start, reconcile, port and probe failure was swallowed. Caught in review, not by the tests then in place.

Rule: read the producer's separator before choosing the test — one value per line → `_list_has`; one space-joined line → `_list_has_word`. A test for a multi-value case is what catches the mistake: the single-value case passes either way.
