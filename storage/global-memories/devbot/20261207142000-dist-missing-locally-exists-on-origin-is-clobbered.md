---
date: 2026-12-07
keywords: ["devbot", "project-dist", "worktree", "config-rollout"]
aliases: ["dist clobbered by cp", "new vs existing dist detection"]
trigger-on: ["devbot-project-config-rollout", "devbot-worktree-create"]
---

## A file present on origin but absent locally is clobbered when treated as "new" in a worktree

`worktree.sh create` cuts from `origin/<default>`, so the worktree carries origin's
`.devbot.project.dist.jsonc` — but the main checkout can lack that file entirely (never created
locally, or deleted), so the repo looks like it has no dist. Classifying it as "new" and copying
`.devbot.project.jsonc` over the worktree's dist replaces curated content (modules, datasources,
kubectl, aws selections) with the machine-local snapshot, and the pull request then shows the whole
file rewritten instead of one block added. Decide with
`git -C <repo> cat-file -e origin/<default>:.devbot.project.dist.jsonc`, never with the main
checkout's `ls`; when the file exists on origin, transform that version in place.
