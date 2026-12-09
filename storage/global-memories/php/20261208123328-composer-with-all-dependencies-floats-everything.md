---
date: 2026-12-07
keywords: ["php", "composer", "minimal-changes", "with-all-dependencies"]
aliases: ["composer -W floats unrelated packages", "lock diff too large"]
trigger-on: ["composer-update", "dependency-bump"]
---

## `composer update -W` rewrites packages the bump never touched

`--with-all-dependencies` pulls every root requirement into the solve set, so a one-package bump drags in unrelated upgrades (`nesbot/carbon`, symfony polyfills) and can even trip a package whose new constraint conflicts with the runtime PHP (`roave/security-advisories` wanted PHP 8.4.28 while the image had 8.4.27, failing the whole update).

Regenerate tightly instead: set the constraints with `composer require --no-update`, then `composer update <pkg> [<pkg>] --with-dependencies --minimal-changes`. On a repo with a tracked lock, reset it to the base branch first so the diff can only show what is required, and finish by diffing package versions between `origin/main` and the working lock — the intended set for a bump is the bumped packages plus whatever their own constraints force.
