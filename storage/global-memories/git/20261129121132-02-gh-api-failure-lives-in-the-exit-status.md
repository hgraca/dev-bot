---
date: 2026-11-29
keywords: ["git", "gh-api", "jq", "slurp", "http-status"]
aliases: ["Cannot index string with string source_type", "gh api prints the error body to stdout"]
trigger-on: ["gh-api-response-handling"]
---

## A `gh api` failure is visible only in the exit status — the body arrives on stdout either way

`gh api` prints the response body to **stdout** whether the call succeeded or not, so a non-empty capture
never means success: only the exit status does. Two consequences. First, `2>/dev/null` on a `gh api` call
throws away the diagnosis — `gh` writes `gh: <message> (HTTP <code>)` to stderr, and that `(HTTP 403)`
text is the only place the status code surfaces (`-i`/`--include` prints headers on stdout instead, but
`--paginate` then repeats them per page). Second, `--paginate --slurp` wraps whatever came back in an
array, so an error object `{"message":…}` arrives as `[{…}]` — valid-looking JSON that passes a bare
`type == "array"` guard and then dies inside a shaping filter (`jq: error … Cannot index string with
string "x"` for `add // [] | [.[] | select(.x)]`, because `add` reduced the object to its values). The
fix is one reader that keeps stdout, stderr and the status apart, and a guard that checks the **pages**
(`map(type == "array") | index(false) | not`), not merely the outer type. And never let a failed read
become an empty result: `|| echo '[]'` turns "cannot tell" into "nothing there", which is how a guard
gets silently dropped.
