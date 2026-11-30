---
date: 2026-11-29
keywords: ["git", "default-branch", "pushurl", "pushInsteadOf", "ls-remote"]
aliases: ["origin/HEAD is stale", "which branch is the default", "push destination"]
trigger-on: ["git-default-branch-detection"]
---

## A repository's default branch must be read from the push destination, not `origin/HEAD`

`refs/remotes/<remote>/HEAD` is a snapshot written at clone time; `git fetch` never refreshes it, so a
default branch renamed on the server still reads as the old name locally — forever. Worse, `git push
<remote>` does not necessarily go where `ls-remote <remote>` looks: `remote.<name>.pushurl` overrides
the fetch URL and may be multi-valued (one push fans out to several repositories), and
`url.<base>.pushInsteadOf` rewrites it again. A tool that validates `origin` and then pushes `origin`
can therefore check one repository's default branch and rewrite another's.

Ask the destination, in this order: resolve the effective URLs with `git remote get-url --push --all
<remote>` (it applies both rewrites), refuse when there is more than one, then read the default with
`git ls-remote --symref <url> HEAD` and accept only a `refs/heads/*` target. Anything else — no
answer, no HEAD, a HEAD pointing at a tag — is an unknown default, and an unknown default must fail
closed: refuse the operation instead of falling back to the stale local snapshot. A `--remote` given
as a URL or path is its own destination (`git remote get-url` fails for it; use the argument).
