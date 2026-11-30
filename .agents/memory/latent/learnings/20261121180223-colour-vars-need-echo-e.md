---
date: 2026-11-21
keywords: ["devbot", "colour", "printf", "tty"]
---

# Colour variables hold literal \033 — only echo -e expands them

## The trap

Every output helper in `src/_shared/functions.sh` uses the `TEXT_*` constants, declared
single-quoted: `TEXT_DIM='\033[2m'`. They are four-character literal backslash escapes, expanded
only when they pass through `echo -e` (or `printf %b`). A helper written the other way —
`printf '  %s%-10s%s\n' "${TEXT_DIM}" "Continue" "${TEXT_CLEAR}"` — prints `\033[2m` verbatim on
the user's terminal.

## Why it hides

The colour block at the top of the file blanks every `TEXT_*` when stdout is not a TTY, so the codes
are non-empty exactly when a human is watching — the one case a captured run never exercises. BATS
tests pipe stdout, so every assertion stays green with the bug in place.

## How to catch it

Force colour on for the assertion: `FORCE_COLOR=1` keeps the escapes intact through a pipe. Assert
the output contains a real ESC byte (`printf '\033'`) and does not contain the literal text `\033` —
see `bin/tests/cmd_harness_tests.bats`, "renders the continuation line with real escape bytes".
