---
date: 2026-12-08
keywords: ["shell", "flock", "fcntl", "lock", "open-file-description"]
aliases: ["flock releases on exit", "advisory lock lifetime"]
---

## `flock` locks bind to the open file description, not the process

`flock -x <fd>` and `fcntl.flock(fd, LOCK_EX)` lock the **open file description** behind the descriptor, so the lock outlives the process that took it and is released only when every descriptor on that description is closed. That is why `( exec 200>file; flock -x 200; sleep 3 ) &` holds the lock through the sleep, and why the macOS fallback `( exec 200>file; python3 -c 'import fcntl; fcntl.flock(200, fcntl.LOCK_EX)'; sleep 3 ) &` holds it too: python exits immediately, but the subshell still has fd 200 open. `flock file -c cmd` releases on exit only because it opens its own description. Code that offers flock-or-python against the same inherited fd works because of this, and a test that reproduces such a holder must keep the descriptor open for as long as it wants the lock held — a reviewer reading "the helper process exits, so the lock must be gone" is wrong twice over.
