---
date: 2026-09-22
keywords: ["devbot", "skills", "opencode", "shadowing"]
trigger-on: ["duplicate-skill-name", "skill-root-shadowing"]
---

## Duplicate skill names come from user skill roots shadowing dev-bot's managed ones

opencode discovers skills from several roots at once — dev-bot's project `.agents/skills/*` (module symlinks plus external modules), the per-user global `~/.agents/skills/`, and a Claude-compat `.claude/skills/` when the project has a `.claude` directory — and logs one `level=WARN message="duplicate skill name"` per collision while registering whichever root it scanned first. Observed: 33 such warnings at session start, from `~/.agents/skills/signoz-*` colliding with the project's `.agents/skills/signoz/*`, and a `.claude/skills/*` copy colliding with `.agents/skills/addyosmani/*` (the `.claude` copy was months older, so which definition won determined whether the agent read a stale skill). It is not fatal — one definition wins — but the winner is scan-order dependent and the log noise hides a real ambiguity. Fix by removing the shadowing copies (delete the `~/.agents/skills/<module-skill>` duplicates a module already provides; refresh or drop the `.claude/skills` copies) so exactly one source is canonical. Enumerate collisions with a grep for `duplicate skill name` in the harness log.
