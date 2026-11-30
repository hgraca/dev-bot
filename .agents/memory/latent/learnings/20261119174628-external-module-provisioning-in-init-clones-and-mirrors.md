---
date: 2026-11-19
keywords: ["external-modules", "devbot-init", "vendor", "agentgateway-skill", "sparse-clone"]
supersedes: ["learnings/20261012140000-external-module-wiring-merge-clone-symlink.md"]
---

# External-module provisioning: init merges, clones and mirrors; only wiring is enablement-gated

Corrects the trigger table in the superseded note, which was true before init learned to provision.

| Step                                                                       | Commands                                                                                             |
| -------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| Merge a module's declaration into `.devbot.global.jsonc::external_modules` | `devbot install`, `devbot up`, `devbot init`                                                         |
| Clone to `vendor/<owner>/<repo>`                                           | `devbot install`/`update`, `devbot module install`, `external-modules` init, **a module's own init** |
| Render the storage mirror                                                  | same paths as the clone — they travel together                                                       |
| Symlink `.agents/skills/<key>`                                             | `devbot init`/`reinit` — the only enablement-gated step                                              |

## Init-time provisioning

`bin/init.sh` now merges declarations before its wiring pass (`_run_global_pre_passes` once, or inline in `_init_wiring` when serial; workers carry `DEV_BOT_DEFER_GLOBAL_EXTERNALS=1`). Without that merge a first `devbot init` cloned a module and never linked it, because `external-modules/init.sh` resolves each declared entry through the global config.

A module can also provision its own entries: `_external_module_ensure_declared <module> <dev_bot_root>` clones only what is missing and does no network work when the checkout exists, so a module's `init.sh` may call it on every run. It renders the mirror after the clone, which is the pairing every other provisioning path uses.

Wiring symlinks point into `vendor/`, never at the mirror — the mirror exists for a module's lifecycle scripts. Leaving the mirror unrendered therefore breaks lifecycle scripts, not the skill link.

## What the storage mirror is not

The mirror (`storage/external-agentic-modules/<name>/`) is a symlink farm over the checkout's configured paths plus its lifecycle scripts. `_wire_one_module` links `.agents/<type>/<name>` straight to `${vendor}/<owner>/<repo>/<path>`, so a clone with no mirror is still a wired skill.

## Sourcing a vendor-published skill

An upstream skill shipped as a ZIP (the agentgateway skills are built into `agentgateway/website` and served from `.well-known/agent-skills/`) cannot be declared by URL — `external-modules` clones git only. Declare the git repository and its skill path instead: `agentgateway/website` → `skills/agentgateway-oss-kubernetes`. The clone is `--filter=blob:none --sparse` over the declared paths, so a 450 MB Hugo site costs that one directory.
