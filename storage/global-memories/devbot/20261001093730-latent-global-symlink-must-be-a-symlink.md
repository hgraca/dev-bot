---
date: 2026-10-01
keywords: ["devbot", "memory", "symlink", "latent-global"]
---

## `latent/global` in the project vault must be a symlink to `storage/global-memories`

`devbot`'s memory init (`src/agentic/memory/init.sh`) is supposed to `rm -rf` any real `latent/global` and then `ln -sfn "${DEV_BOT_ROOT}/storage/global-memories" "${vault}/latent/global"`. When that step does not run (or something recreates the path afterwards) the project ends up with a **real directory** at `latent/global` holding a stale subset of the shared store — e.g. 39 files vs the store's 944 — and there is no error, because searching still works (mdctx/qmd index the _real_ `storage/global-memories` path, not the symlink).

The trap is silent: cross-project lessons written to `latent/global/<tech>/` per the memory-management skill then land in the stale project-local copy instead of the shared store, so global knowledge stops accumulating while every search keeps succeeding. Detect it with `test -L <vault>/memory/latent/global` (a real dir, or an inode count well below `storage/global-memories`, is the tell), then re-run the memory module's init / `devbot reinit`. When writing a global note while the symlink is broken, write straight to `storage/global-memories/<tech>/` so it reaches the shared store.
