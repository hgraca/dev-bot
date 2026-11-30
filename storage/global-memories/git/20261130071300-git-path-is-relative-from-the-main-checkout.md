---
date: 2026-11-30
keywords: ["git", "git-path", "worktree", "info-exclude"]
trigger-on: ["git-rev-parse-git-path", "worktree-exclude-file"]
---

## `git rev-parse --git-path` is relative from the main checkout and absolute from a linked worktree

With `-C <repo>`, `git rev-parse --git-path info/exclude` prints `.git/info/exclude` when `<repo>` is
the main checkout, but an absolute `<main>/.git/info/exclude` when it is a linked worktree. The
answer is relative to the *repository*, not to the calling process, so a caller whose working
directory differs — `--project <repo>` from anywhere else, a hook, a tool invoked from a sibling
checkout — resolves the relative form against its own directory. Anything written through it lands in
the wrong place, silently: in a lock file's case the real lock is never taken and every later run
waits on nothing, in an ignore file's case the entry goes to a file git never reads.

Anchor it before use: if the output has no leading `/`, prefix the repository root. Prefer that over
`--path-format=absolute`, which is git 2.31+ and breaks the older floor some repos still declare.

```sh
_exclude_file_for() {
  local root="$1" rel
  rel="$(git -C "${root}" rev-parse --git-path info/exclude)"
  case "${rel}" in
    /*) printf '%s\n' "${rel}" ;;
    *) printf '%s/%s\n' "${root}" "${rel}" ;;
  esac
}
```

The same call from a worktree also answers `<main>/.git/info/exclude` rather than a per-worktree
path — `<main>/.git/worktrees/<slug>/info/exclude` exists but is never read — so entries written
there are repository-wide, not scoped to that worktree.
