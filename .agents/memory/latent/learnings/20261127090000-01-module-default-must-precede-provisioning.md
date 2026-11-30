---
date: 2026-11-27
keywords: ["devbot", "modules", "enablement", "migration", "reconcile"]
aliases: ["disabled by default does not reach the module gate", "module script runs before config reconcile"]
---

# A module default must be readable before the module script runs

`bin/install.sh` and `bin/update.sh` run every module's script (`_run_module_script --all`) **before**
`_run_config_migrations` and `_reconcile_global_config`, so on the update that first crosses a release,
the machine's config still holds no key for a newly added module. `_devbot_get_disabled_modules` reads
"absent" as enabled, and the module provisioned itself — installing a binary and rewriting shell rcs — on
a release whose dist says `false`. The migration that writes the explicit `false` runs afterwards, too
late to stop it.

Two fixes, both shipped: the enablement gate (`_devbot_module_enabled`) falls back to the **shipped
dist** (`$DEV_BOT_ROOT/.devbot.global.dist.jsonc`) when neither the project nor the global config names
the module, so the release default is authoritative immediately; and the 1.25.0 migration writes the key
only where the config names the module nowhere (`set_module_flags.py --if-absent`), so a machine's own
`true` survives. Reordering update.sh was rejected: the migration phase also records the version and
reinits every project, and moving that ahead of module provisioning changes far more than this needs.

Also worth knowing: `_devbot_disabled_module_names` used to shell out to `jq`, which is not a
prerequisite — a host without it answered "nothing disabled" and enabled everything the config disabled.
It now parses with python3, which `bin/install.sh` already requires.
