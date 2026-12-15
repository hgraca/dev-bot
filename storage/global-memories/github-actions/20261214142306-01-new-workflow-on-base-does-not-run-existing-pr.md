---
date: 2026-12-14
keywords: ["github-actions", "pull-request", "workflow-dispatch", "required-status-check"]
aliases: ["Expected Waiting for status to be reported", "new workflow never runs on open PR", "close reopen does not fire new workflow"]
trigger-on: ["github-actions-required-check-never-reports", "github-actions-new-workflow-on-base"]
---

## A workflow added to the base branch does not run on PRs cut before it

When a workflow file is added to a base branch (e.g. a new guard installed on `main`), pull requests whose head predates the addition never create a run for it, so a required check it reports sits at **"Expected — Waiting for status to be reported"** forever. Closing and reopening the PR does **not** help: the reopen event re-runs workflows already associated with the PR, but it does not recompute the merge ref, so the newly added file stays invisible. A new commit does — `synchronize` recomputes it.

To fire the check without adding a commit, call `workflow_dispatch` **against the PR's head branch ref**:

```bash
gh workflow run <workflow-file>.yml --repo <owner>/<repo> --ref <pr-head-branch>
```

This only works if that ref contains the workflow file (so the branch must already include the commit that added it) — otherwise GitHub answers `HTTP 422: Workflow does not have 'workflow_dispatch' trigger`, because it resolves the workflow definition from the given ref. When it works, the run's check lands on the ref's head SHA, which is the PR's head SHA, so it satisfies the required check on the PR.

Do not rely on close/reopen for this case, and do not conclude the workflow is broken when no run appears.
