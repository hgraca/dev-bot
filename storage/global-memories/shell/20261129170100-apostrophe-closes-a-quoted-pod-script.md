---
date: 2026-11-29
keywords: ["shell", "bash", "heredoc", "syntax-check"]
aliases:
  ["apostrophe breaks bash -c", "unexpected EOF while looking for matching"]
---

## An apostrophe inside a single-quoted `bash -c` script closes it

Passing a script to a pod with `kubectl exec … -- bash -c ' … '` means one apostrophe in the script's text — a message such as `cannot set the realm's transport` — ends the quoting early. The failure is reported as `unexpected EOF while looking for matching '"'` at the _end_ of the file, so it reads like a truncated file rather than a stray character. Never put prose with apostrophes inside such a script; either drop the apostrophe or pass the message as a positional argument. The check that catches it is mechanical and belongs in every commit that touches a script: `for f in $(git ls-files '*.sh'); do bash -n "$f"; done`. A suite that runs only integration tests will not run it — `bash -n` is its own step, and skipping it is how such a break reached a default branch.
