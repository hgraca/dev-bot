---
date: 2026-11-18
keywords: ["devbot", "commit_memory", "git-info-exclude", "memory vault"]
aliases: ["memory not shared", "new learnings ignored", "silently ignored memory"]
---

## `commit_memory: false` silently hides new memory notes in a repo whose team already commits the vault

With `workspace.commit_memory` false (the built-in default), `memory/init.sh` writes `.agents/memory` into `.git/info/exclude`. In a repo where teammates already commit the vault (GET-E `core` tracks ~170 files under `.agents/memory/{active,latent,reference}`; `flight-service` tracks `active/project.md`), the already-tracked files keep updating on pull, so everything looks shared — but every **new** note this developer's devbot writes is ignored and never reaches the team, with no warning (`remember-session` just skips the commit). Detect it with `git ls-files .agents/memory | head` (non-empty) plus `git check-ignore -v .agents/memory/latent/learnings/x.md` (matches `.git/info/exclude`). Fix it team-wide by setting `"workspace": {"commit_memory": true}` in the committed `.devbot.project.dist.jsonc`, then re-run `devbot init` so the exclude block is rewritten. Do not add a blanket `.agents/` rule to `.gitignore`: it would shadow the vault even with `commit_memory: true`.
