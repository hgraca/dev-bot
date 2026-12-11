---
date: 2026-12-04
keywords: ["devbot", "waiting-for-pty", "background", "session-marker"]
aliases: ["PARTIAL used for a running wait", "claimed a wait that never started", "background job turn ending"]
---

# A turn that started a background wait ends on `[WAITING_FOR_PTY]`

On the v2 harness a long wait runs as a `background` shell job, and that job's completion notification
is what resumes the session — so the turn that starts it ends on `[WAITING_FOR_PTY]`, not on a
work-terminal marker. A work-terminal marker says the work cannot go on for some other reason and
invites a human to chase it; used for a wait it misreports the state, and the idle hook cannot tell
the two apart.

The worse failure seen in one session is the unbacked announcement: prose saying "waiting on the
review" with no process started, ended on a work-terminal marker — nothing catches it because the
marker never claimed a wait. The check is mechanical: start the job, keep the job id, then write the
marker. A wait that was never started is not a wait; if the start call failed, the honest marker is
`[BLOCKED]`.
