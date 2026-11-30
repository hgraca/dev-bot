---
date: 2026-11-28
keywords: ["make", "positional-goal", "phony", "prerequisites"]
aliases: ["make qa <branch>", "MAKECMDGOALS", "goal swallowing"]
---

## Swallowing a positional argument in make keeps the target's prerequisites

`make cmd <arg>` can be made to work by defining a no-op rule for the extra goal, computed from `$(filter-out cmd,$(MAKECMDGOALS))`. The trap: if `<arg>` happens to name an existing target, defining `that: @:` replaces only its **recipe** — the target's prerequisites still run. `make qa reset` therefore still executed `reset`'s `purge up test creds`, which purges the cluster, before doing anything with the branch. There is no way to unset prerequisites from a second rule. The safe shape is to keep the project's operation names in a variable (`.PHONY: $(PROJECT_TARGETS)`), check the positional value against it at parse time, and `$(error …)` with the alternative spelling (`use BRANCH=reset`) when it matches. Two smaller traps on the same pattern: the value must reach the recipe through the environment (`export NAME := $(value)`, read `$${NAME}`), because make substitutes text into the shell and a quote in the value is executable syntax; and a goal that is not a valid identifier still breaks make's own parser (`missing separator`) before any recipe runs.
