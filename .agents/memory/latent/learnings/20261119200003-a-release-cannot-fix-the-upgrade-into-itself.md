---
date: 2026-11-19
keywords: ["devbot", "update", "upgrade", "gitignore", "stash"]
aliases: ["the transition release cannot repair itself", "bootstrapping an update fix"]
---

# A release cannot fix the upgrade _into_ itself

Making the module pins machine-local (gitignored `versions.env`, committed `versions.env.dist`) broke the transition on every machine that had ever run `devbot update`: the pins were modified _tracked_ files, so `bin/update.sh` stashed them, checked out the release that no longer tracks them, and the pop failed with `CONFLICT (modify/delete)` — leaving `DU` unmerged paths and a kept stash entry. After that, `git stash push` refuses the index ("needs merge"), so **every later update aborts** naming neither the pin nor the fix.

## Why it cannot be fixed from the release that introduces it

`devbot update` executes the `bin/update.sh` already in the checkout: the script that stashes and jumps is the _old_ one. Code shipped in the new release only runs on the run _after_ the jump — so a repair there is real but arrives one run late, and an aborting run never gets there.

## What to ship and what to tell people

- Ship the repair anyway: `_resolve_ignored_conflicts` (untrack unmerged paths that the new release gitignores, keeping them on disk) runs at the **start** of the run as well as after a failed pop, so a machine in the broken state heals on its next update instead of staying stuck.
- Name the one-time manual line in the release notes and PR body, because the stuck machine cannot reach the fix on its own: `git rm --cached -f <paths> && git stash drop`.
- The general rule: any release that **stops tracking a path** someone may have locally modified needs an upgrade note. Removing a tracked file is a data-migration event for every checkout with local changes to it.
