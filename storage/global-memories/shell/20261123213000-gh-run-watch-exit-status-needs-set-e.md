---
date: 2026-11-23
keywords: ["shell", "gh", "gh-run-watch", "set -e", "exit-status"]
aliases: ["loop reported success on a cancelled run", "set -u is not set -e"]
trigger-on: ["gh-run-watch-loop", "shell-fail-fast"]
---

## `gh run watch --exit-status` needs `set -e`, not `set -u`

`gh run watch <id> --exit-status` returns non-zero when the run fails **or is cancelled**, but a shell
loop without `set -e` ignores it and keeps going. A merge-and-watch loop written with only `set -u`
merged a PR, watched its deploy get cancelled, printed its own success line, and moved on to the next
step — reporting a shipped deploy that never happened.

```bash
set -eu            # -u alone is not fail-fast
for n in 92 93; do
  gh pr checks "$n" || { echo "ERROR: checks not green"; exit 1; }
  gh pr merge "$n" --squash
  sha=$(gh pr view "$n" --json mergeCommit --jq .mergeCommit.oid)
  run=$(gh run list --workflow=deploy.yml --commit "$sha" --limit 1 --json databaseId --jq '.[0].databaseId')
  gh run watch "$run" --exit-status --interval 15   # non-zero on cancelled too
done
```

Two related traps: `gh pr checks --required` exits non-zero when a repo has **no required checks**
configured (it does not mean "all checks passed") — use plain `gh pr checks`, which exits 0 only when
every check passed. And a cancelled GitHub run marks its in-progress step with ✗, which reads like a
real failure in the log; check `conclusion` before diagnosing the step.
