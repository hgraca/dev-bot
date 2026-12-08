---
date: 2026-12-06
keywords: ["inline-shell", "claudecode", "skills", "markdown-guard"]
aliases: ["bang before backtick", "inline_shell_tests", "rendered as a shell command"]
---

# A code span ending in an exclamation mark is an inline shell directive

## The trap

A markdown code span whose last character is `!` opens the harness's inline-shell syntax. In a command file or a skill body the renderer runs the text after that span as a shell command and drops its stderr into the prompt the user reads, so an innocent `` `!` `` — writing "a `!` after the type" in a release skill did it — silently executes the rest of the line.

## The guard

`src/harnesses/claudecode/tests/inline_shell_tests.bats` scans every `src/**/commands/*.md` and `src/**/skills/*/SKILL.md` for the literal two characters `!` followed by a backtick, and CI's Bats slice fails on the first hit with `not ok ... no command or skill carries a bang directly before a backtick`. The guard only covers those two body kinds: the same characters in a module's `docs.md` or a `.sh` comment pass the scan, so fix them for readability, not to satisfy CI.

## The fix

Never end a code span on `!`. Name the token in prose instead — "a type or scope ending in an exclamation mark" — or wrap the larger shape (`` `feat!:` ``) whose span ends on the colon.
