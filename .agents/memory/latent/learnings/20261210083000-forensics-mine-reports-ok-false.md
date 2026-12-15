---
date: 2026-12-10
keywords: ["forensics", "mine", "doctor", "engines"]
---

# `forensics mine` reports a zero-unit run as `ok: false`, not a non-zero exit

A mine whose unit extraction failed for **every** file writes a valid commit/change store, so it
exits `0` and prints `ERROR:` lines — the failure is in the JSON `ok` field and its `errors` list.
Any caller must read `ok`; keying on the exit code sees success and renders an empty hotspot table
that reads as "nothing to analyse" (that was the original defect, fixed in `forensics-lib.py`).

Two adjacent traps in the same module:

- **`doctor` is project-scoped.** `devbot tool forensics doctor --project <dir>`; without `--project`
  it checks the working directory. From a worktree that has its own `node_modules`, `doctor` reports
  `ts: ok` while the repository actually being mined reports `MISSING` — the mismatch surfaces only
  as a mine that extracts nothing.
- **Engines are per checkout.** They install under `<checkout>/storage/forensics/<lang>`, so a fresh
  worktree has none. Provision per project before mining; only the languages the repo's tracked files
  use, or a TS-only repo pulls PDepend, Go and the JDK too.
- The TS plugin rejects a pinned `typescript >= 6` and reports `engine.via`; `via: project` means the
  project's own copy outranks the scratch engine, so `provision` cannot fix it — the repo must be
  pinned to `^5`. Only a `via: scratch` rejection is provisionable.
