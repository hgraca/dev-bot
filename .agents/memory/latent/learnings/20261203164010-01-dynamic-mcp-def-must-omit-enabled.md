---
date: 2026-12-03
keywords: ["dynamic mcp", "enabled", "opencode", "mcp registration"]
---

# A dynamic MCP def that declares `enabled` locks in whatever the config holds

`_register_dynamic_mcps` in the opencode **v1** harness treats the `enabled`
field as user-owned: when both the existing `opencode.jsonc` entry and the emitted
def declare it, the config's value is carried onto the def and the two are
compared with that field removed — so the module's value never lands and the
stale one survives. The **v2** harness has no such carry-over: it replaces any
entry whose definition differs. `mcp-sync` writes the harness's own enablement
back into `opencode.jsonc`, so the value that gets carried is whatever the user
last connected or disconnected.

A module that owns its server's switch must therefore emit the def WITHOUT
`enabled` — `k8s`'s `kctl-*` and `amplitude` both do. Omission is compared
whole against a stale entry, so it is replaced, and the canonical default
(`true`) applies. Emitting `enabled: true` to "turn it on" cannot work on v1:
the entry is carried, compared equal, left `false`, and init still reports
success.

## Where it bites

`src/agentic/amplitude/init.sh` shipped `enabled: true` first, and every
upgraded project that had ever held `enabled: false` kept it while the module
printed `registered (enabled, eu)`. The guard is a harness test that starts from
a stale `enabled: false` entry and asserts the replacing def clears it
(`src/harnesses/opencode/tests/dynamic_mcp_tests.bats`, "a def that omits
enabled replaces a stale disabled entry").
