---
date: 2026-11-20
keywords: ["jsonc", "v2config", "opencode", "silent-failure"]
---

# A JSONC textual writer has three ways to corrupt the file, and one way to hide it

`src/harnesses/opencode-v2/lib/v2config.py` splices entries into `opencode.jsonc`
as text so comments and key order survive. Four defects in that one function cost
a whole reinit's MCP registration:

1. **A trailing comma is already a separator.** Appending `,\n<entry>` after a
   member that ends in a JSONC trailing comma writes `},,` — `write()` then
   refuses to replace the file, so the edit silently does not land. Reuse the
   comma that is there instead of adding one.
2. **The comma must follow the value, never the comment after it.** With
   `"a": 1 // note`, inserting after the last non-space character puts the comma
   _inside_ the comment. Find the last real value with a scanner that skips
   strings and comments, put the comma right after it, and append the entry after
   the comment's line.
3. **A comments-only container has no member to hang a separator on.** Both the
   empty-container and the comments-only path must keep the inner text; a fast
   path that rebuilds the container from scratch deletes the user's comments.
4. **`if merge-mcp …; then _ok …; fi` has no `else`.** The caller discarded the
   exit status, so a refused write left the reinit reporting success while every
   `kctl-*` server was missing. Check the status, print the writer's own last
   error line, and make the run fail.

The same bug class lives in `src/_shared/merge_mcp_jsonc.py` (the v1 writer),
which inserts before the closing brace and doubles a trailing comma the same way.

**Testing it needs no permission tricks**: `cmd_merge_mcp` calls `load(path)`
before it splices, so an `opencode.jsonc` that is already unparseable makes
`merge-mcp` fail on its own — which is exactly the branch that must warn and
exit non-zero.
