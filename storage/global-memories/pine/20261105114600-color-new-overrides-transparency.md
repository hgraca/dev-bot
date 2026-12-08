---
date: 2026-11-05
keywords: ["pine", "color.new", "transparency", "label", "dimmed"]
aliases: ["color.new overrides", "dimmed colour turns bright", "nested color.new"]
---

## `color.new()` sets absolute transparency, so wrapping a dimmed colour makes it bright again

In Pine, `color.new(base, transp)` returns `base` at **that** transparency — it
does not multiply or adjust an existing alpha. Wrapping an already-dimmed colour
therefore discards the dimming:

```pine
filtCol = color.new(pathCol, 55)          // muted
label.new(..., color=color.new(filtCol, 20))   // back to 20% — bright
```

The label looks identical to the live one and the "disabled" state silently
disappears. Fix: keep the base colour opaque and compute transparency at each
use site:

```pine
pc = color.new(pathCol, ok ? 20 : 62)         // one call, explicit value
label.new(..., color=pc)
```

Same trap in `line.new` and box `border_color`/`bgcolor`. When a script has a
"filtered/greyed" branch that swaps `color.gray` for a tinted alternative, audit
every downstream `color.new(...)` around the swapped value — each one resets the
transparency.
