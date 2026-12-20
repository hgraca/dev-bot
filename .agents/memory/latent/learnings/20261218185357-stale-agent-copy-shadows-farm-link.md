---
date: 2026-12-18
keywords: ["devbot", "agent-farm", "link_agents", "reinit", "shell-permission"]
---

# A stale regular-file agent copy shadows the shipped farm link

A consumer project's `<devbot_dir>/agents/` can hold regular-file copies of dev-bot agents left by an
old install (before the symlink layout). `_link_agents` (`src/tools/devbot-cli/functions.sh`) links
only a missing name; for a non-symlink file it warns `agents/<name>.md exists but is not a symlink —
leaving it` (now naming the fix: remove a stale copy and re-run `devbot reinit`). The stale copy wins,
so that agent runs an old definition — a critic copy predating `2dae39d0` still carried
`permission: bash: {"*": deny}`, so every shell call failed `permission.rejected: Permission denied:
shell` and its `devbot:grade-tools` row was never written.

Detect: `find <project>/.agents/agents -maxdepth 1 -type f -name '*.md'` lists the non-symlinks.
Verify a copy is dev-bot's own before deleting: `git show <pre-change-commit>:src/...` was
byte-identical to the stored file in the kosmos incident. Fix: delete the stale dev-bot copies, run
`devbot reinit` in the project, then run `opencode reload` — a running opencode v2 service kept
serving the deleted file's `shell` deny until reloaded (verify effective permissions through
`/api/agent?location[directory]=<project>`). Leave a project's own agents alone: a file with no
dev-bot counterpart (e.g. `ui-designer.md`) is the user's, not a stale copy.
