---
date: 2026-12-11
keywords: ["shell", "sigquit", "busybox", "timeout", "signals"]
trigger-on: ["shell-signal-trap", "timeout-wrapper"]
---

## BusyBox /bin/sh starts children with SIGQUIT ignored, and its timeout does not forward it

When a script is launched through `/bin/sh -c` under BusyBox (Alpine images, many dev containers), the child shell inherits SIGQUIT as `SIG_IGN`, and POSIX forbids a non-interactive shell from trapping a signal it inherited as ignored — so `trap ... QUIT` silently does nothing and the process never drains. Verify with `/proc/self/status`: `SigIgn` bit 3 set means QUIT is ignored, and the shell's own `SigCgt` will never include it however the script traps it. Two further traps compound it: BusyBox `timeout` does not forward QUIT to its child at all, while GNU `timeout` resets the child's dispositions before exec — so a test can pass on a developer host and fail in the same image. If a test must prove QUIT handling, launch the subject with job control (`set -m`) so a backgrounded child does not gain SIG_IGN, send the signal to the process itself rather than through a wrapper, bound the case with a watchdog, and probe trappability under the same conditions before asserting — otherwise skip the case with its reason instead of reporting a code failure.
