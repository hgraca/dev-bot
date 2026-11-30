---
date: 2026-11-18
keywords: ["python", "replace", "prettier", "edit", "verification", "formatter"]
---

## A string replace that silently misses is worse than one that fails

Editing with `s.replace(old, new)` — in a scripted pass over many files — does **not** raise when
`old` is absent. It returns the input unchanged, the file is written, and the change simply is not
there. The dangerous part is the follow-up: the agent reports the fix, the tests still pass (because
the code never changed), and the defect survives review behind a confident claim.

Two ways this bit in one session, both on the same feature:

1. A formatter hook re-indented the file after a read, so the `old` strings taken from that read no
   longer matched. Eleven edits across four files no-op'd; the suite stayed green because nothing had
   changed.
2. A `conversations.replies` pagination fix was "applied" twice and never landed. A later Copilot
   round caught it — the review thread had already been answered claiming it was fixed.

Rules that would have caught both:

- **After any formatter runs on a file you are about to edit, re-read it.** Do not reuse anchors from
  before the format pass.
- **Assert the replacement count** when scripting edits: `assert s.count(old) == 1` before writing, or
  `assert old in s`. If the anchor is gone, fail loudly — a scripted edit that reports success
  without verifying is a lie with good manners.
- **Verify by reading the changed region**, not by the absence of an error. For a behaviour fix, the
  cheapest proof is the test that would fail without it.
