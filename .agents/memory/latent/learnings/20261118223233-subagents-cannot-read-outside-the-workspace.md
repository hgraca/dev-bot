---
date: 2026-11-18
keywords: ["subagent", "external_directory", "permission", "delegation", "review"]
aliases: ["subagent cannot read /tmp", "permission.rejected external_directory", "pass evidence in the prompt"]
---

# A subagent's file tools stop at the workspace boundary

## The trap

A reviewer subagent asked to verify a dependency claim reported it could not read `@opencode/plugin@2.3.0`'s type definitions: its `read`/`glob` calls on `/home/herberto/.bun/install/cache/...` failed with `permission.rejected: external_directory`. The orchestrator (or a plain shell command) had no such restriction — it had already read the same package from a `npm pack` extraction — so the delegation prompt's premise ("verify against the installed types") was impossible to satisfy for the subagent, and the finding weakened to "unverified".

## What to do

- Do not delegate a verification whose evidence lives outside the project directory. Read it yourself and hand the conclusion, quoted, in the prompt.
- Or stage the evidence inside the workspace (extract the tarball under the worktree and cite that path), then delegate against it.
- Treat a subagent's "could not read X" as a boundary report, not a finding: it describes the sandbox, not the code.
- The same boundary applies to any tool a subagent runs through the harness's file API; shell commands are not the same channel and may still reach the path.
