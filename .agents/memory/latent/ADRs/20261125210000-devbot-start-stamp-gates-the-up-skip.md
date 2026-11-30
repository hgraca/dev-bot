---
date: 2026-11-25
keywords: ["devbot", "up", "stamp", "probe", "startup"]
see: ["learnings/20261125210200-sourcing-bin-up-sh-executes-a-full-up.md", "ADRs/20261126132000-devbot-up-sequence-locked-across-starts.md"]
---

## The bare `devbot` skips `up` only on a recorded completed start, never on liveness alone

`bin/up.sh --is-up` (exit 0 = skip) requires all of: a **stamp** for this project whose wiring sha and `codebase-memory` mount root still match, every container recorded in that stamp still running, and every compose service the project's enabled modules declare running. Liveness alone was rejected: `bin/up.sh` converges three populations — the `src/` compose scan (`_docker_up`), services a module's own `up.sh` starts outside that scan (the datasources gateway is rendered per project), and non-service side effects (external-module sync, model pulls, image rebuilds, GPU reconcile). A probe built only on the compose set therefore answers "up" for a project that never started, while another project holds the shared containers. The stamp is the evidence that _this_ project's sequence already ran; the wiring sha invalidates it on a config change or `devbot update`, the recorded mount root on a widened codebase-memory root, and the recorded container list on a module-owned service that stopped. Writes are all-or-nothing by construction: `main()` clears the stamp before its first step, `_run_service_scripts` now publishes `MODULE_SCRIPT_FAILED` (same contract as `_run_module_script`), and `_record_start` writes a new stamp only when no module script failed and at least one container was listed.
