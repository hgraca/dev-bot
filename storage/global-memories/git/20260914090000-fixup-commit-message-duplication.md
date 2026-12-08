---
date: 2026-09-14
keywords: ["git", "fixup", "commit message"]
---

## `git commit --fixup=<sha> -m "text"` duplicates the auto-generated subject if your own `-m` repeats it

`git commit --fixup=<sha>` automatically sets the commit message's first line to `fixup! <target's subject>` — it does NOT ignore extra `-m` flags, it appends them as additional paragraphs. Passing your own `-m "fixup! <same subject>"` (e.g. out of habit, trying to be explicit) produces a message with the `fixup! ...` line duplicated twice in a row (once auto-generated, once from your `-m`). Only pass the commit BODY as additional `-m` arguments (e.g. `git commit --fixup=<sha> -m "Explains what this fixup addresses and why."`) — never repeat the subject line yourself. If it happens anyway, `git commit --amend -m "fixup! <subject>" -m "<body>"` fixes it (the amend replaces the whole message, so this time the duplicate goes away as long as you don't repeat it a third time).
