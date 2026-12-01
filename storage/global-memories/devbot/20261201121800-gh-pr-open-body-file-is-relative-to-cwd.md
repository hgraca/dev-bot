---
date: 2026-12-01
keywords: ["devbot", "gh-pr-open", "body-file", "cli"]
aliases: ["cannot read body file", "body-file resolved against cwd"]
trigger-on: ["devbot-gh-pr-open"]
---

## `gh-pr-open --body-file` resolves the path against `--cwd`, not the shell's directory

Passing an absolute path makes the tool join it onto `--cwd` and fail with a doubled path:

```
ERROR: cannot read body file: [Errno 2] No such file or directory:
'/…/driver-service/.agents/worktrees/chore-…/driver-service/.agents/worktrees/chore-…/.pr-body.tmp'
```

Use a bare filename and let `--cwd` resolve it, having written the file inside that same checkout:

```bash
printf '%s\n' "$body" > "$W/.pr-body.tmp"
cd "$W" && devbot tool gh-pr-open --title … --body-file .pr-body.tmp --cwd "$PWD"
rm -f "$W/.pr-body.tmp"
```

Related: `mktemp` writes to `/tmp`, which is outside the approved external directories in a session
rooted above the repos — writing the body inside the worktree avoids both problems.
