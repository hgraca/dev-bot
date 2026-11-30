---
date: 2026-11-29
keywords: ["force-push", "guards", "workspace", "git-force-push"]
aliases: ["allow_force_push", "sanctioned force push", "force push guardrail"]
---

## Force-pushing is a tool call, gated per project, never a shell command

`workspace.allow_force_push` (boolean, default `false`, project config first then global) unlocks
exactly one route to a force-push: the `git` module's `git-force-push` MCP tool
(`devbot tool git-force-push`). The shell guard is untouched and stays absolute — a hand-typed
`git push --force`, `-f`, `--force-with-lease`, `--mirror`, `+refspec`, an inline
`alias.`/`remote.`/`push.` config, or any of those behind a runner or a `VAR=` prefix is still
blocked, so the tool is the route rather than a loophole. The tool carries three checks the caller
cannot skip: the config switch, a lease pinned to the head captured before the rewrite
(`--expect <sha>`, required — a lease compared against the local remote-tracking ref is a plain
`--force` once anyone fetches the branch), and a refusal of the default branch (`main`/`master` by
name, otherwise read from the **resolved push destination**, refusing when it cannot be validated).

Rationale: the human gate on rewriting published history was the friction that made every squashed
pull request a handover. Moving the decision into a per-project switch keeps the default safe, keeps
the four-eyes property where it is cheap (the pull request is still reviewed and merged by the human)
and removes the toil where the project has said the rewrite is routine. The switch is a guardrail, not
a sandbox — the agent can write the config it obeys — so the docs say so rather than promising a
boundary. The publish still stops at the merge, which stays the human's.
