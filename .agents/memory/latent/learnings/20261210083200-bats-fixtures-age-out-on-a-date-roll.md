---
date: 2026-12-10
keywords: ["bats", "fixtures", "git", "dates"]
---

# BATS fixtures that commit "now" age out the day the clock passes the window

A fixture that runs `git commit` and then asserts against a fixed `--since/--until` window works on
the day it is written and breaks at the next date roll: two `mine` tests in
`src/agentic/forensics/tests/robustness_tests.bats` committed at "now" against
`--until 2026-12-09`, so on 2026-12-10 they produced no files at all — the mine succeeded with zero
units and the assertion on `"ok": false` failed, looking like a regression in production code.

Pin the dates and widen the window:

```bash
GIT_AUTHOR_DATE="2026-06-01T12:00:00+00:00" GIT_COMMITTER_DATE="2026-06-01T12:00:00+00:00" \
  git -C "${repo}" commit -qm "feat: seed"
# … --since 2026-01-01 --until 2026-12-31
```

A bare `--since` also means "now o'clock" to git, so a fixture dated earlier on the same day is
excluded even within the window — use full instants when the boundary matters.
