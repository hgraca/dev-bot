---
date: 2026-11-18
keywords: ["devbot", "_devbot_get_disabled_modules", "harness", "config precedence"]
aliases: ["disabled modules empty project dir", "harness from cwd"]
---

# `_devbot_get_disabled_modules` with no project path means "the current directory"

The function takes an optional `project_dir`. An empty argument is not "no project": downstream helpers default it to `pwd` (`local project_dir="${1:-$(pwd)}"`), so `devbot list` — which calls it with no path — still honours a _project-level_ `harness` in the directory it runs from. The module maps are the exception: they stay global-only when no path is given.

Inlining those helpers into one interpreter launch (2026-11-18, the init-performance work) dropped exactly that: the harness resolved from the global config, so a project stating `harness: claudecode` was ignored by `devbot list`. Anyone re-implementing this resolver must keep the asymmetry explicitly — module maps read only the global config without a path, the harness reads the cwd's project config — and pin it with a test that runs from the project directory with no argument.
