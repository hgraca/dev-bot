---
date: 2026-11-04
keywords: ["mcp_translate", "refresh_modules", "canonical-manifest", "opencode"]
---

# A new canonical MCP key reaches existing installs only via the refresh list

> **Updated 2026-11-28 (PR #236).** The refresh moved out of `reset.sh` into init on both
> harnesses and now REPLACES a stale entry, carrying the entry's own
> `enabled`/`disabled` across, instead of dropping it. The corrected recipe is
> at the end; the history below still explains the failure modes.

`mcp_translate.py` fails loudly on an `ENTRY_KEYS` member it does not know, but silently **drops nothing** — the corollary is that a new canonical field exists only once three things agree: `ENTRY_KEYS`, `_validate_entry`, and the per-harness branch of `translate()`. Adding a key to a module's `mcp.json` without all three makes the manifest invalid, and adding it to the translator without the refresh list leaves every existing project on the old shape.

Registration is skip-if-exists (`merge_mcp_jsonc.py`), and `mcp_key_is_current.py` compares the translated template against the config entry, so a config entry lacking the new key reads as **stale**. But only the modules named on an explicit per-harness list are refreshed — `refresh_modules` in `bin/init.sh` (flat `mcp.<key>` shape) and in `src/harnesses/opencode-v2/init.sh` (nested `mcp.servers.<key>`) — and every other module's entry is treated as user-owned and survives reinit forever. The two lists carry the **same** modules: a config migrated from the v1 harness keeps that era's entries verbatim (`migrate_v1.py` copies them), so a module listable on v1 must be listable on v2 or the move strands it.

So shipping a new canonical field is a five-part change: translator key + validation + emission, the module manifest, **both** `refresh_modules` lists, a test asserting the v2 list still equals the v1 list (plus the module is on the v1 list), and — when the field is a switch — a test that the user's value survives the replacement. Replacing rather than dropping matters for that last part: dropping hands the key back to the module default and silently switches a working server off, which is why the refresh lives in init, where the translated definition and the config's own value are both in hand. `enabled` and `timeout` are both opencode-only and dropped for claudecode, which carries startup budget separately (`MCP_TIMEOUT`); the translator comment says so, keep that contract when adding the next one.
