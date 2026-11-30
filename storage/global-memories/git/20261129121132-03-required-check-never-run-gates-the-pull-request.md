---
date: 2026-11-29
keywords: ["git", "required-checks", "rulesets", "merge-gate", "pull_request-event"]
aliases: ["Expected — waiting for status to be reported", "check never ran", "PR blocked by a check that does not exist"]
trigger-on: ["github-required-check", "github-merge-gate"]
---

## A required check that has never run on a pull request blocks it until a `pull_request` event fires

Making a status check required does not make it run. A pull request whose head commit predates the check —
the workflow was added later, or the branch was cut before it existed — sits on _Expected — waiting for
status to be reported_, and the merge is blocked by something that will never arrive on its own. The check
context comes from the `pull_request` event, which GitHub runs from the PR's **merge commit** (base + head),
so the workflow does exist for such a PR; what is missing is an event to trigger it. Close and reopen the
pull request (`gh pr close N && gh pr reopen N`): that fires `pull_request: reopened`, the workflow runs
from the merge commit, and the check reports — without adding a commit to the branch, which is why it beats
an empty-commit push. For the same reason, a `pull_request`-triggered workflow added in its own PR already
reports on that PR. Two related traps when reading the gate: a check that has not registered yet is
_absent_ from `gh pr checks --required`, not pending, so it reads as green; and a check red because it
guards against unfolded `fixup!` commits is red by design until the squash — that one is excluded from
graceful gates by name (or, in a repo whose `test` job merely runs the guard, read once after the squash).
