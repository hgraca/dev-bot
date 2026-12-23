---
date: 2026-12-03
keywords: ["php", "composer", "dev-tools", "configuration"]
aliases: ["dev-tools.sh in scripts", "bash plugin creates root config"]
trigger-on: ["<ORG>-dev-tools-config-path"]
---

## The dev-tools composer plugin copies its config template into `scripts/`

`make=true` makes `Plugin.php` copy the whole `src/Bash` folder into `<project>/scripts/`, `dev-tools.sh` included — and that file is the *template* for the bash installer, not the project's configuration. A composer-managed project is configured by `composer.json` `extra`, so the copy is dead weight that reads like settings; worse, the bash plugin resolves its config at `$ROOT_DIR/dev-tools.sh` and, finding none, writes an all-defaults file there, so a project ends up with two config files and one of them wins depending on which path runs.

Fixed in dev-tools 0.7.83.0: both implementations exclude `dev-tools.sh` from the copy, and `plugin.sh` skips the whole config resolution when `composer.json` declares `<ORG>/dev-tools` (no read, no file created). Legacy bash-managed projects keep the root file — it is their only configuration. When bumping dev-tools with this change, also delete the stale `scripts/dev-tools.sh` from each consumer; the plugin no longer refreshes it.
