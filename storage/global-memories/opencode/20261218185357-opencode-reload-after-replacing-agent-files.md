---
date: 2026-12-18
keywords: ["opencode", "reload", "agent-definitions", "permissions"]
---

## Replacing agent files needs `opencode reload` on a running service

An opencode v2 service does not pick up a replaced agent definition on its own: after
`<project>/.opencode/agents/<name>.md` was deleted and re-created as a symlink to a newer file, the
running service's `/api/agent?location[directory]=<project>` still reported the old `shell` deny rule
from the deleted copy. `opencode reload` (the CLI subcommand) made the service serve the new
definition — the old deny was gone and only the new rules were listed. When a script rewrites an
agent file in place (a reinstall, a relink, a stale-copy cleanup), run `opencode reload` and re-query
`/api/agent` to confirm the effective permissions changed before trusting the new agent.
