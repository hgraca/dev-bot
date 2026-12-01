---
date: 2026-11-30
keywords: ["devbot", "git-worktrees", "vendor", "composer", "worktree-sh"]
aliases: ["worktree_link", "per-worktree vendor", "pre-copying vendor"]
---

## A per-worktree `vendor/` costs 11 seconds, so hard-linking it buys nothing

`worktree.sh create` hard-links `vendor/` and `node_modules/` from the main checkout by default, and there is no config key for the link set — only the per-invocation `--link`/`--no-link` flags. That link is what makes `vendor/composer/installed.json` and `autoload_*.php` a single inode shared by the main checkout and every worktree, which is the root of the recurring "stale vendor" failures. Measured on `GET-E/core` (702 MB, 32,981 files, 3.5 GB warm composer cache in the container): a fresh isolated `composer install --no-scripts` takes **11.3 s**, a read-only pass over the tree (`tar -cf /dev/null`) 1.8 s, and `cp -al` 0.6 s. Pre-copying or hard-linking therefore saves nothing worth having — any copy still needs a `composer install` afterwards to reconcile a branch's lockfile, so copy-then-install is never cheaper than install alone. The right configuration is no link at all (`worktree.sh create <branch> --project <owner> --no-link`), letting `make up-worktree` → `.install-php` install composer (~11 s) and pnpm (~6 s) per worktree; `node_modules` already behaves that way because the hard link usually fails and pnpm installs from its store anyway. Disk cost is 702 MB + 2.2 GB per live worktree. The permanent form needs a `workspace.worktree_link` key in `.devbot.project.jsonc` consumed by `create`, since a flag every caller must remember will be forgotten.
