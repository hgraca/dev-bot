---
date: 2026-12-07
keywords: ["mcp-manifest", "vars", "signoz", "config-override", "migration"]
see: ["ADRs/20260908213000-mcp-manifest-consolidation.md"]
---

## A manifest may declare config-backed variables, and its default lives in the config

A canonical `mcp.json` can interpolate `{var:NAME}` and declare the value at its root:
`"_vars": {"NAME": {"section": "signoz", "config": "mcp_url", "default": "…"}}`. `section` names the
config block (`{"signoz": {"mcp_url": …}}`), `config` the key, `default` is optional. Resolution is
project → global → default through `resolve_project.resolve_setting`, and **every caller must pass
`--project`/`--global-config`** — the translator, the staleness oracle, the v1/v2/claudecode init
paths, and both runtime-manifest paths in `src/_shared/functions.sh` — or an overridden entry reads as
stale on every reinit and is replaced forever (`bin/tests/init_tests.bats` asserts the call sites,
anchored to the invocation rather than the file).

Three rules carry the design. **A deployment default belongs in config, not code**: the signoz
endpoint ships in `.devbot.global.dist.jsonc` and reaches existing installs through
`migration_up-1.28.0` (`src/_shared/migrate_signoz_mcp_url.py`), so the module declares no literal.
**An unset variable is a configuration gap, not a broken manifest**: `resolve_vars` raises the
distinct `UnsetVar`, and `--batch` emits `{"module": …, "skipped": …}` — the harness warns and skips
that module's servers while every other module registers, where a genuine manifest error stays
`{"error": …}` and fails the run. **Only `None`/blank means unset**: `false`, `0` and a list must reach
the string check and fail loudly, never fall through to a default.
