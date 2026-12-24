---
date: 2026-12-24
keywords: ["herdr", "state-label", "done", "state_text", "report-metadata"]
aliases:
  [
    "sidebar shows done not label",
    "idle label never renders",
    "paused turn looks finished",
  ]
---

## A herdr state label keys on the displayed status word — label `done` too

herdr resolves a `pane report-metadata --state-label STATUS=TEXT` entry by the status word it is
about to draw for the pane (`agent_sidebar.rs`: `labels.get(status_text(agent.agent_status))`), and
an idle pane nobody has viewed yet projects as `done`, not `idle` (`pane_agent_status`:
`(Idle, seen=false) => Done`). A publisher that labels only `idle` therefore never renders on an
unviewed pane — it keeps showing `done`, which reads as finished. Emit the label for both keys
(`--state-label idle=X --state-label done=X`, repeatable in one call) so the text shows whether or
not the pane has been viewed. The projection also governs queries: default `herdr agent wait`
matches `Idle`, `Done` and `Blocked`, while an explicit `--until idle` matches only after the pane
is viewed; rollups and the finished notification read the projected status too and ignore the
label. The `state_labels` map still cannot move the semantic state — see
`herdr/20261129164500-state-label-is-the-only-state-lever.md` for which source owns it.
