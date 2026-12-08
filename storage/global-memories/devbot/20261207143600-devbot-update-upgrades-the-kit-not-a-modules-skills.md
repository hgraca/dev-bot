---
date: 2026-12-07
keywords: ["devbot", "module-skills", "update", "storage"]
aliases: ["skill refresh", "refresh signoz skills", "update external skills", "storage/<module>/skills"]
trigger-on: ["devbot-module-skill-refresh", "devbot-update-scope"]
---

## `devbot update` upgrades the whole kit — a module's own update.sh refreshes its skills

`devbot update [tag]` runs `bin/update.sh`: it fetches the newest release tag and detach-checks-out
that tag, runs the versioned config migrations, `npm update`, every tool's and module's `update.sh`,
then reinits every registered project. Asking it to "refresh one module's skills" therefore moves the
entire kit's version — on a branch checkout it reports "not a release checkout" and skips the move,
but on a stale release it rewrites HEAD.

The targeted path is the module's own script — the same code `bin/update.sh` runs for each
`src/agentic/*` module: `bash <DEV_BOT_ROOT>/src/agentic/<module>/update.sh`. It re-fetches only that
module's assets (e.g. signoz skills via `npx --yes skills add SigNoz/agent-skills`) and swaps them under
`storage/<module>/.skills.lock`.

Module skill trees are machine-wide and mounted per project by symlink —
`.opencode/skills/<module>` → `<DEV_BOT_ROOT>/storage/<module>/skills` — so an in-place refresh reaches
every enabled project with no `devbot reinit`, and `storage/` is gitignored so nothing is committed.
Because the tree carries no version stamp, verify freshness by diffing it against a `--depth 1` clone
of the upstream repo rather than trusting the fetch's own "copied" output.

An MCP server a module pins by image tag (signoz: `src/agentic/signoz/docker-compose.yml`) is **not**
moved by the skills update; that needs a tag bump.
