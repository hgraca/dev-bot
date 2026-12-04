---
date: 2026-12-03
keywords: ["shell", "bash", "source", "version guard", "heredoc"]
trigger-on: ["bash-version-guard", "sourced-library-preamble"]
---

## A sourced file runs command by command, so a version guard at its top fires before later syntax errors

`source lib.sh` under bash 3.2 does not read the whole file first: bash parses and executes one complete command at a time, so a guard placed as the first command — `if (( BASH_VERSINFO[0] < 5 || (BASH_VERSINFO[0] == 5 && BASH_VERSINFO[1] < 2) )); then printf 'FATAL: requires bash >= 5.2\n' >&2; exit 1; fi` — runs, and its `exit 1` leaves the caller before the newer syntax further down is ever parsed. That makes one guard at the top of a shared library enough to refuse an old shell from every script that sources it, with a named version instead of a syntax error from deep in the file. Verify it rather than assuming: `docker run --rm -v "$PWD:/repo:ro" bash:3.2 bash -c 'source /repo/src/_shared/functions.sh'` must print the message, because a guard that never runs looks exactly like one that does until you test it on the old shell. One caveat about parseability below 4.2: bash 3.2 misparses an apostrophe inside a single-quoted heredoc that sits within `$( )` — a `module's` inside a `<<'PY'` body reports an unmatched quote, and the error points at end-of-file rather than the line — so keep such heredoc bodies free of apostrophes, or move them out of command substitution, when the file must stay parseable on old bash.
