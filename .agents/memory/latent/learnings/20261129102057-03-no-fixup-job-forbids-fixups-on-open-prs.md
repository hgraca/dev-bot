---
date: 2026-11-29
keywords: ["ci", "no-fixup", "git", "pull-request"]
aliases: ["fixup rejected by CI", "PR-stage correction must be a plain commit"]
superseded_by: ["learnings/20261212215802-01-fixups-on-an-open-pr-are-pushed-then-squashed.md"]
---

# This repo's CI forbids `fixup!` commits on a pull request

> **Superseded in part by** `learnings/20261212215802-01-fixups-on-an-open-pr-are-pushed-then-squashed.md` (2026-12-12) — a PR-stage correction is still a fixup, pushed for each review round and squashed before hand-back; the real constraint is that none sits on the published head.

`.github/workflows/ci.yml` runs a `no-fixup` job that rejects `fixup!`, `squash!` and `amend!` **subjects** anywhere in the pull request's `base..HEAD` (falling back to the default branch on a manual run). The required status check is the gate job named exactly `test`, so one fixup commit fails the pull request on its own.

That contradicts the general dev-bot rule that a PR-stage correction is recorded with `git commit --fixup` (`ADRs/20261024022740-pr-stage-fixups-and-memory-commits.md`). In **this** repository the fixups-and-squash discipline applies only while the branch is still local: once a pull request is open, a correction is a plain conventional commit, and the squash happens on merge. Check `gh pr list --head <branch> --state all` before reaching for `--fixup`.

The job also deliberately avoids `grep -q` when scanning subjects — `pipefail` plus SIGPIPE from `git log` would turn the scan into a false "no fixups found".
