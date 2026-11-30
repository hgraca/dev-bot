---
date: 2026-11-20
keywords: ["init", "exit-code", "reinit", "module-failure"]
---

# A module init that fails is recorded and ignored — check it, and only for the harness

`_run_module_script` (`src/_shared/functions.sh`) runs each module's `init.sh`
inside `if bash …; then _ok; else _warn; fi` and exports the count as
`MODULE_SCRIPT_FAILED`. It never aborts, so a module's own `exit 1` — including
the harness refusing to start — is invisible to `bin/init.sh`, which then writes
the `.devbot.project.sha` baseline and prints the success banner. A reinit that
lost every MCP server looked healthy.

Two things had to change together:

- `_init_wiring` records `MODULE_SCRIPT_FAILED` after the **harnesses** pass and
  returns non-zero before `_devbot_write_config_sha`, so the wiring stays marked
  incomplete and the next start repairs it.
- the wiring-only re-entry (`DEV_BOT_WIRING_ONLY=1`) ended with a bare `exit 0`;
  it now propagates `_init_wiring … || exit 1`, and `_wire_project` → the caller
  already handles a non-zero child.

**Only the harness pass counts.** An optional tool module that cannot provision
(no docker, no GPU, a CI fixture) is normal; aborting on those made
`devbot init scaffolds a project directory` fail in CI. The harness pass is where
the config and the MCP servers are published, so that is the one whose failure
means "half-wired".

Related: `src/harnesses/opencode-v2/lib/v2config.py` used a fixed `.devbot-tmp`
name; two writers editing the same config could delete each other's candidate
when one failed to validate. Use a unique temp file and copy the source mode
before `os.replace`, or a rewrite of a 0600 config widens it.
