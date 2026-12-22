---
date: 2026-12-22
keywords: ["polyrepo", "session-root", "cwd", "resolve_setting"]
aliases: ["governing config depends on cwd", "tool cwd child session"]
---

# A polyrepo session's governing config is decided by its session root, not the target

## What happens

`resolve_project.resolve_setting` applies a polyrepo's governing config to a child only when the
_session root_ resolves into a registered polyrepo. With no explicit session root the root falls
back to `DEV_BOT_PROJECT_ROOT` / `DEV_BOT_SESSION_ROOT`, then the **process working directory**. A
tool invoked with its cwd inside a child checkout (or a child's worktree) therefore sees the child
as the session and reads the child's own config, while `project-for-path --session-root <polyrepo>`
reports the polyrepo's — the two disagree although both are "in the same polyrepo session".

## How to apply

- Pass `--session-root <polyrepo root>` (or export `DEV_BOT_PROJECT_ROOT`) to every tool whose value
  depends on the governing config: `project-for-path`, `project-memory` and `git-force-push` all
  accept it.
- When testing polyrepo agreement, set up both cwds deliberately: from the polyrepo root the child is
  governed by the polyrepo; from the child the child's own config wins (the documented session-root
  rule).
- Machine-wide per-project calculations (module gate `--union`, datasource sidecar demand) pass each
  project as its own session root so they stay on that project's config regardless of cwd.
