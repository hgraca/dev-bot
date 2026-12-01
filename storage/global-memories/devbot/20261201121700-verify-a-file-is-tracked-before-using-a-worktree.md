---
date: 2026-12-01
keywords: ["devbot", "worktree", "commit_memory", "gitignore"]
aliases: ["worktree created for a gitignored file", "check tracked before choosing worktrees"]
trigger-on: ["devbot-worktree-workflow", "devbot-project-config-change"]
---

## Check a file is tracked before choosing the worktree mechanism

The `worktrees` workflow exists so _commits_ land on a branch. A gitignored file produces no commit,
so there is nothing for a worktree to isolate: `.devbot.project.jsonc` is ignored in every project
(per-repo `.gitignore` or `.git/info/exclude`), which means `workspace.allow_force_push` and friends
must be edited in the **main checkout**, where `project-for-path` reads them. Creating a worktree
first produced two empty worktrees, a hard-link warning, and a remove/branch-delete cleanup — all
avoidable with `git check-ignore -v <file>`.

The trap is asking the human to choose between "worktree + PR" and "main checkout" before checking
that fact: tracked status is not a preference, it collapses the choice to one option. Verify, then
ask only about what is genuinely open.

The same check separates the two dist-file cases: `DEV_BOT_ROOT/.devbot.project.dist.jsonc` is the
toolkit template `init.sh` reads, while a project's own `.devbot.project.dist.jsonc` is a tracked,
hand-maintained mirror that **nothing consumes** — worth updating for the record, never for behaviour.
