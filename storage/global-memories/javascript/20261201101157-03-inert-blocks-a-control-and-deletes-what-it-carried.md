---
date: 2026-12-01
keywords: ["javascript", "react", "inert", "accessibility", "disabled"]
trigger-on: ["disabled-control", "read-only-ui"]
---

## `inert` blocks a control; it also deletes what the control was carrying

`<span inert>{children}</span>` is the tidy way to make a subtree unreachable from one place — it
leaves the tab order and the accessibility tree, so no screen reader offers a button that cannot
work. That is right for a pure action and wrong for anything stateful, because the removal is total:
the control's *meaning* goes with it.

Three examples from one pass, all caught in review rather than by tests: a task-completion
`Checkbox` was the only exposure of "done" (the row's title carried it as a CSS class only); an
unseated-guests list was made inert, so those names existed for nobody using assistive tech; a 1–5
rating radiogroup went with it, hiding the couple's own score.

Rule: reach for `inert` when the subtree *is* the action (a button group, a dialog trigger). For a
control whose state is information — a checkbox that shows status, a list whose rows are the
content — set `disabled` on the control instead: it stays in the tree, announces "disabled", and
keeps reading as state. Where the row itself is the trigger, `disabled` on the row `<button>` keeps
the text readable and announced, which a wrapper cannot.
