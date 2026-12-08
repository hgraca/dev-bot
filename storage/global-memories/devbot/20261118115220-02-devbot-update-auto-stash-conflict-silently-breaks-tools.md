---
date: 2026-11-18
keywords: ["devbot", "update", "stash", "merge-conflict"]
aliases: ["update.sh auto-stash", "conflict markers break a tool"]
trigger-on: ["devbot-update", "git-stash-pop-conflict"]
---

## `devbot update`'s auto-stash can leave conflict markers and break tools silently

`bin/update.sh` stashes local changes, detach-checks-out the newest release tag, and pops the stash. When the pop conflicts it leaves the file with `<<<<<<< Updated upstream` / `=======` / `>>>>>>> Stashed changes` markers and a `UU` status in a detached-HEAD checkout — and **nothing fails loudly**: any tool that imports or sources that file breaks at runtime while the updater exits 0. On 2026-11-18 an unresolved pop in `src/agentic/graphify/tools/graphify-serve-shim.py` made the graphify MCP server die with `SyntaxError: invalid syntax` at line 194; opencode marked the server failed permanently, so all `graphify_*` tools were gone with no error in the session. After any `devbot update`, check `git status` for `UU` and `grep -nE '^(<<<<<<<|=======|>>>>>>>)'` the tracked files; resolve by restoring the pristine file (`git checkout HEAD -- <path>`) rather than hand-merging, and leave `stash@{0}` in place as the record of what the pop lost. A detached checkout makes the lost work easy to miss, because `git branch` shows nothing and the stash is easy to forget.
