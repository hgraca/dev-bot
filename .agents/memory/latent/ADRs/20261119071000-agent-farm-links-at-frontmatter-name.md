---
date: 2026-11-19
keywords: ["agent-farm", "harness", "opencode-v2", "symlink", "default-agent"]
see: ["learnings/20261029133938-command-rename-leaves-stale-farm-links.md", "global/devbot/20261119073935-agent-id-comes-from-the-path-below-the-farm.md"]
---

## The agent farm links one file per agent, named at its frontmatter `name:`

The `.agents/agents/` farm is flat — `devbot.md`, `scout.md`, `teamlead.md` — one symlink per agent file, named at the agent's frontmatter `name:` and reconciled by `_link_agents` in `src/tools/devbot-cli/functions.sh`; the old `<module>/` directory link is removed and a foreign link or file of the same name is warned about and left alone. The reason is that an OpenCode 2 host derives an agent id from the path below `.opencode/agents` (`<dir>/<name>.md` → `<dir>/<name>`), so a module-directory link registered `devbot/devbot`: the `agents` entries in `opencode.jsonc` and `default_agent: devbot` then matched nothing, and the host served a prompt-less agent of that bare name instead — every session booted with no persona and none of its session-start rules (scout delegation, worktree workflow) ran. Flat links make id == name on v1, v2 and claudecode, so the existing config overrides merge into the real persona. `agent_names_tests.bats` now asserts the v2 dist's names and default agent, and `link_agents_tests.bats` covers the farm's conversion and pruning.
