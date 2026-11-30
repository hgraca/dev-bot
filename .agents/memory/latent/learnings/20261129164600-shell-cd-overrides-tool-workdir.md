---
date: 2026-11-29
keywords: ["shell", "cwd", "workdir", "git", "commit"]
aliases: ["wrong repository", "committed to main by mistake", "workdir ignored"]
---

# A `cd` in the shell command overrides the harness's workdir

The shell tool's `workdir` sets the process directory, but a command that opens with
`cd /path/to/main && …` replaces it before the tool runs. Everything launched afterwards — including an
MCP/CLI tool that resolves its repository from the process cwd — acts on that directory instead.

Observed as a false defect: `devbot tool commit` was reported as ignoring the worktree, because the
call was written as `cd /home/herberto/Development/Get-e/dev-bot && devbot tool commit …` while
`workdir` pointed at a linked worktree. Git answered for the main checkout — `On branch main … nothing
to commit` — and the tool was correct the whole way. A probe in a throwaway worktree confirmed it: with
no `cd`, the same call committed in the worktree.

Guard: pass the directory through `workdir` (or the tool's own `--cwd` / `-C`) and leave `cd` out of
the command body. When a tool looks like it is acting on the wrong checkout, run `pwd` in the same
`workdir` before blaming it.
