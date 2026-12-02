---
date: 2026-11-29
keywords: ["devbot", "boot", "herdr", "compose-union", "module-scripts"]
aliases: ["devbot owns the boot", "herdr owns the panes", "shared stack selection"]
see: ["learnings/20261129190700-devbot-module-gate-dist-default.md", "learnings/20261201203157-herdr-presence-test-is-not-command-v.md"]
---

## devbot owns the boot, herdr owns the panes — and only the stack is shared

A bare `devbot` brings the container stack up and then hands the terminal to herdr, which restores its panes, each already running its harness in the session it had when herdr last exited. Inside a herdr pane `devbot` starts the harness directly and runs no `up`; `--gui` and harness arguments also bypass herdr, because they ask for the harness itself. The discriminator is `HERDR_ENV=1` **and** `HERDR_PANE_ID`, the pair the pane-title plugins already key off; the bypass set and the module gate live in `_devbot_herdr_wanted`, `_devbot_boot_launcher` adds the binary check on top, and the wiring in `cmd_harness` is separately testable. The shell-rc wrapper that used to run `devbot up --owner herdr` is retired: devbot launches herdr itself, so the `--owner` claim registry had no remaining caller and was deleted with it.

A boot with the module enabled and no binary **installs herdr** before it decides who takes the terminal, on the module's own `install.sh`, serialised on a devbot lock and skipped when the lock cannot be taken. Presence is resolved `HERDR_BIN_PATH` → `PATH` → the installer's landing dir, so an install that lands off `PATH` counts — that order is the single home for the question, and `command -v` alone is not it.

The two selections are deliberately **not** the same set. Containers are install-level — one compose project serves every harness and every project — so compose selection is the **union over every registered project** (`_devbot_get_shared_disabled_modules`); a cold boot otherwise kept only the first project's modules, and a session in another project then found its service missing. Module `up.sh` scripts are the opposite: they receive `PROJECT_DIR` and write into it (codebase-memory primes that project's index, aws records its verification), so running another project's script would mutate a project that disabled the module. Readiness is sound per project for the same reason — a gateway started for another project is not one this project's harness talks to, and that project's own start runs its readiness check.

Rejected: running the module scripts over the shared set too. It sounds tighter ("everything we start, we prepare") but the scripts are project-scoped, so it trades a missing readiness probe for writing into projects that opted out.
