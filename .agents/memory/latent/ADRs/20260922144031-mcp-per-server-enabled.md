---
date: 2026-09-22
keywords: ["devbot", "mcp", "manifest", "harness", "enabled"]
supersedes: ["ADRs/20260908213000-mcp-manifest-consolidation.md"]
see: ["ADRs/20260917212754-hybrid-mcp-declared-not-sniffed.md"]
---

## MCP servers may ship wired but not started: a canonical per-server `enabled` field

The manifest consolidation (ADR `20260908213000`) made module enablement the **only** gate: an enabled module's servers are wired into every harness, and `mcp_translate.py` rejected any `enabled` key outright as a migration mistake. The cost of that purity grew with the tool-schema footprint — chrome-devtools (~6.5k tokens of schema) and playwright (~3.5k) inject into every session, and signoz, the per-datasource gateways and jetbrains' IDE port start a process per harness instance whether or not the project uses them. The only off-switch was disabling the module, which also drops its skills and tools (for the browser modules the MCP server is essentially the whole module), or hand-editing a gitignored `opencode.jsonc`.

**Scope of the reversal**: the consolidation ADR's architecture stands unchanged — one canonical `mcp.json` per module, one shared translator, tokens for divergence, structural exceptions. What this ADR reverses is its _module gate policy_ clause: "no per-server `enabled` field and no per-harness enablement".

**Decision**: `enabled` is a first-class optional canonical key (`ENTRY_KEYS` in `src/_shared/mcp_translate.py`), defaulting to **true** when absent so no existing manifest changes shape. A manifest declaring `"enabled": false` ships its server **wired but not started**. The three static manifests (`chrome-devtools`, `playwright`, `signoz`) declare it directly; `datasources` and `jetbrains` emit it in the runtime manifests their inits generate.

**The field is honored by opencode only, and that asymmetry is deliberate.** opencode's `mcp.<name>.enabled` is a real per-server flag: the server stays registered and one config edit (or the harness UI) turns it on without re-running init. Claude Code's `.mcp.json` has no per-server on/off — an `enabled`/`disabled` key there is ignored upstream (anthropics/claude-code#33958 and #43865: servers carrying `"disabled": true` still connect) — so the translator **drops** the key and the server stays wired enabled on that harness. Writing the key into `.mcp.json` would be worse than useless: it would claim a state the client does not honor. Claude Code's own levers are not a substitute a manifest can carry either — `disabledMcpjsonServers` is a hard reject (the server could never be re-enabled from the UI), and the `/mcp` toggle is per-project user state in `~/.claude.json`.

**Rejected alternatives**: (a) hardcoding a module list in the registration scripts — keeps the schema pure but scatters the same knowledge across both harness inits and keeps it out of the module; (b) writing `disabledMcpjsonServers` for claudecode — see above, it blocks re-enabling; (c) omitting the server from `.mcp.json` for claudecode — the server would silently vanish rather than be off, and the dynamic-manifest path already reads `enabled` as a wire/don't-wire gate, so `false` would have that effect by accident (**adopted 2026-10-03 — see the amendment below**).

**Propagation is part of the change, not a follow-up.** opencode registration is merge-only (skip-if-exists), so a manifest that changes shape does not reach an installed config on its own. Two mechanisms close that: `chrome-devtools` joins the refresh list (stale entries were dropped so init re-registers the canonical shape — `playwright` and `signoz` were already listed; see the amendment below for where that list lives now), and `_register_dynamic_mcps` in `src/harnesses/opencode/init.sh` now **upserts** — a dynamic def that differs from the registered entry replaces it, while a matching def is left untouched so reinit stays byte-idempotent. The upsert also fixes a latent bug independent of this change: a dynamic module could previously never change what it emits.

**A user's switch is theirs.** `enabled` is user-owned **wherever the module declares the field**: once the config carries a value, the staleness comparison ignores `enabled` and the dynamic upsert carries the config's value onto the emitted def, so no reinit can undo a server the user switched on. The module default still applies where the config expresses no opinion — that is what lets a release newly declaring `enabled` reach existing installs — and an `enabled` on an entry whose module does **not** declare the field stays stale, so the pre-consolidation leftover is still cleaned up. The rejected alternative was module ownership (let the default win and document the overwrite): it would leave every user who switched a server on to redo it after each reinit, and with no supported way to persist the choice.

**Consequences**: a project that wants chrome-devtools or playwright sets `mcp.<name>.enabled: true` in `opencode.jsonc` (restart required — opencode reads its config once at startup) or toggles it in the harness; on Claude Code the same servers are always on. `docs/mcp-config.md` carries the schema and the asymmetry, `docs/mcps.md` marks the disabled-by-default servers, and the module manifest test for signoz flipped from asserting the key's absence to asserting its value.

**Amendment (2026-10-03, audit-76) — alternative (c) adopted.** claudecode now **omits** an `enabled: false` server from `.mcp.json` instead of wiring it enabled (`src/harnesses/claudecode/init.sh:_wire_mcp`). The rejection above was reconsidered after audit-76: a wired-enabled server the project does not use started and failed in-container (signoz, `ConnectionRefused`) — a live defect — whereas a server that is simply absent never runs and costs nothing. The projected cost of (c), "silently vanish rather than be off", is the intended end state, and it matches opencode's registered-but-not-started behaviour (no process, no tool schema). The translator still drops the key; only the harness wiring changed. `docs/mcp-config.md` and `docs/create-a-module.md` carry the updated asymmetry.

> **Updated 2026-11-28 (PR #236).** The refresh list is no longer reset's:
> it lives in init on both harnesses — `refresh_modules` in `bin/init.sh` and in
> `src/harnesses/opencode-v2/init.sh` — and a stale entry is **replaced** with the
> canonical definition while the entry's own `enabled`/`disabled` is carried
> across. That makes the switch this ADR introduced survive a reinit instead of
> falling back to the module default. Every module on the list now declares
> `enabled` (it is what makes the value user-owned), and the v2 list mirrors the
> v1 list because a migrated config carries v1-era entries.
