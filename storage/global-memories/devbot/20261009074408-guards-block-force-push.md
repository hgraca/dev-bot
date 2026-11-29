---
date: 2026-10-09
keywords: ["devbot", "guards", "force-push", "git", "git-force-push"]
aliases: ["force push prohibited", "push --force blocked", "allow_force_push"]
---

## The guards block force push — the git-force-push tool is the only route

`git push --force` is refused by dev-bot's `guards` hook, and so is every other force-push form the
guard's token scan knows: `-f` (bundled included), `--force-with-lease[=…]`, `--mirror`, a
`+<src>:<dst>` refspec, an inline `alias.`/`remote.`/`push.` config, and any of them wrapped in
`bash -c`, `env`, `xargs` or another command runner (a leading `VAR=value` does not hide the git
command). The block is intentional and must never be worked around by hand.

The one sanctioned route is the `git` module's **`git-force-push`** tool
(`devbot tool git-force-push`, MCP `git-force-push`):

- it refuses unless the owning project sets `workspace.allow_force_push: true` — read the effective
  value with `devbot tool project-for-path <file> --key allow-force-push`;
- it always refuses the default branch, whether `origin/HEAD` names it or the remote has to be
  asked, and refuses outright when the default cannot be determined;
- `--expect <sha>` is **required** — the lease is pinned to the head captured before the rewrite
  (`git rev-parse origin/<branch>`), because a lease compared against the local remote-tracking ref
  is a plain `--force` once anyone has fetched the branch. Pass `--expect ''` for a branch that is
  not pushed yet.

When the switch is `false`, or the tool refuses, stop and ask the human: they own the decision to
rewrite shared history. Report the exact command (`git push --force-with-lease=<branch>:<sha>
origin <head>:<branch>`) and the rewritten range so they can act. Ordinary fast-forward pushes are
unaffected.

The switch is a guardrail, not a sandbox: the agent can read and write the project's own config, so
a project that must prevent the rewrite depends on the guard and the review, not on this key.
