---
date: 2026-12-07
keywords: ["git", "credential-helper", "gh", "https-remote"]
aliases: ["snap gh path missing", "could not read Username for github.com"]
---

## A stale gh credential-helper path breaks HTTPS remotes while SSH keeps working

When `~/.gitconfig` holds
`credential.https://github.com.helper = !/snap/gh/<revision>/gh auth git-credential` and that snap
revision no longer exists (gh reinstalled through another package manager), every HTTPS remote
fails with `fatal: could not read Username for 'https://github.com': No such device or address` —
git falls through to a prompt, and with no tty it aborts. SSH remotes in the same workspace keep
working, so the failure looks repository-specific when it is protocol-specific. Diagnose with
`git config --list --show-origin | grep -i credential` plus `git -C <repo> remote get-url origin`;
fix by pointing the helper at the installed `gh`, or by switching that repository to the SSH URL its
siblings already use.
