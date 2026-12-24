---
date: 2026-11-29
keywords:
  ["herdr", "report-metadata", "state-label", "state_text", "report-agent"]
aliases:
  ["pane state", "sidebar state text", "working vs idle", "agent looks idle"]
superseded_by:
  ["herdr/20261224160630-state-label-keys-on-displayed-status-word.md"]
---

## Only the pane's lifecycle owner moves its state; a publisher moves the words

> **Superseded in part by** `herdr/20261224160630-state-label-keys-on-displayed-status-word.md` (2026-12-24) — the label lookup keys on the projected status word (`done` until the pane is viewed), so an `idle`-only label never renders on an unviewed pane.

herdr's sidebar state (`idle`/`working`/`blocked`) comes from the integration that holds the pane — for opencode, `herdr:opencode`, which maps `session.idle` → `idle`. A second source cannot change it: `pane report-agent --state working` is accepted and then dropped once the pane already has a session identity (`TerminalState::set_hook_authority_at` returns early on `current_session_owner_conflicts`, and a takeover needs a `session_ref` plus a resumable plan for that agent), and taking the pane outright strands it as `unknown` after `release-agent`, because the previous owner lands in the suppressed set and is never re-detected. A tool that only wants the pane to read differently has one lever: `pane report-metadata --state-label STATUS=TEXT` (0.6.3+, alongside `--token`). The label _replaces_ the state word — the sidebar's `state_text` row token reads `state_labels[status] ?? default` — while waits, notifications and workspace rollups keep reading the semantic state. `--clear-state-labels` is scoped to the reporting `--source`, so one publisher cannot wipe another's labels, and setting plus clearing the same field in one request is rejected. Rendering is opt-in: the default agent rows are `[["state_icon", "machine", "workspace", "tab"], ["agent"]]`, so a label stays invisible until `state_text` joins a row. The consequence to plan for: an agent whose work outlives its turn (a background job the harness resumes later) is genuinely `idle` to its runtime, only a label can say otherwise, and `herdr agent list` keeps reporting `idle`/`done` while the sidebar shows the label — by design, not a bug to chase. Metadata reports carry no authority check, which is exactly why the label path works where `report-agent` does not.
