---
date: 2026-12-03
keywords: ["gh-pr-watch", "event-streams", "review-loop", "polling"]
---

## `gh-pr-watch` waits on the pull request's event stream, with polling as the fallback

Decision (2026-12-03, ARC-1162): the wait between reads is event-driven. `--transport auto|event|poll` defaults to `auto`, which uses `gh event listen` where the binary ships it and the pull request is on github.com, and sleeps otherwise; `event` attempts the stream wherever the URL points and `poll` pins the old behaviour. The listener is bounded by `--interval`, and that bound is what covers the events it misses before attaching: every iteration re-reads the pull request, so a missed event costs at most one interval — the bound polling already had — while an event wakes the wait immediately. A listener that fails mid-run (an old gh, another host, an account without the preview, a hang) switches to sleeping for the rest of the run instead of failing the wait, and the digest's `transport:` line plus the JSON `transport` field name what did the waiting, so a fallback is visible rather than silent. The tool's contract is untouched: the outcome is still the exit code, `waits` still counts the sleeps, and `--until green` keeps its declared-gate logic. Correctness rests on the listener being only a wake-up — it never decides an outcome, so a duplicate or a late event cannot change the answer.
