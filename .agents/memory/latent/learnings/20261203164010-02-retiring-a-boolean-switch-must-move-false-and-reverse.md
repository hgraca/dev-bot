---
date: 2026-12-03
keywords: ["config migration", "migration down", "modules map", "amplitude"]
---

# A migration that retires a boolean switch moves both values and reverses

`amplitude.enabled` became `modules.amplitude` in 1.27.0. Two defects surfaced in
review, both from treating the migration as a deletion:

- **Moving only `true` drops an explicit per-project override.** A project with
  `amplitude.enabled: false` under a globally enabled server simply lost its
  key, inherited the global `true`, and the new init started the server there.
  Move `false` too: absent and `false` are interchangeable only when the default
  is false — not when a global value is what gets inherited.
- **A skipped down half loses the opt-in on a downgrade.** The pre-1.27.0 init
  still gates the server on the retired key, so the down half has to write it
  back from the new switch. It over-applies to a config that never named the old
  key — the one state the up half cannot distinguish — and that trade belongs in
  the migration comment rather than in a silent loss.

The moves run per file (`_migration_config_paths`: the global config plus every
registered project's), because the legacy gate resolved the same way — project
value over global.

## Shape that held up

`migrate_amplitude_switch.py <config> <up|down>` keeps the boolean in one place:
`_existing_flag`/`_set_flag` (owned by `set_module_flags.py`) write the module
map, `_without_member` cuts the retired property line-wise, and the rewrite is
parsed back before it replaces the file — a config whose `enabled` shares a line
with a value it must keep is refused, byte-identical.
