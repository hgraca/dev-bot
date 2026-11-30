---
date: 2026-11-29
keywords: ["devbot", "commit_memory", "dist-jsonc", "reinit", "git-exclude"]
aliases: ["memory notes never published", "blanket memory ignore", "commit_memory reset on reinit"]
trigger-on: ["devbot-workspace-config", "devbot-reinit"]
---

## A `workspace` key absent from the project's dist is regenerated from the global default on every reinit

`devbot reinit` rebuilds `.devbot.project.jsonc` from `.devbot.project.dist.jsonc`, so a `workspace` key set only in the gitignored runtime file is lost: the merged config falls back to `.devbot.global.jsonc::workspace`, whose `commit_memory` defaults to `false`. Memory's `init.sh` then writes a blanket `${devbot_dir}/memory` line into `.git/info/exclude` — it does so only when `commit_memory` is not `true` — and from that point every capture stays local: the notes are written, they are invisible to `git status` because the whole vault is excluded, and they never reach the standing memory pull request. The symptom is a large silent backlog discovered only when the flag is turned back on; 66 notes had accumulated here. State the key in the project's **dist** file, not just the runtime one, so the setting survives the copy that regenerates it. The blanket exclude line is a symptom of the flag, never the thing to fix by itself — and the same reasoning applies to every other `workspace` key (`workflow`, `type`), which a reinit silently resets the same way.
