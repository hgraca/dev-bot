---
date: 2026-11-29
keywords: ["shell", "envsubst", "templating", "manifest"]
---

## Render the manifest before substituting, or make the rewrite match both forms

A pipeline that rewrites a manifest then runs `envsubst` on it silently misses any rule that matches
the *placeholder*: `envsubst '$ROOT' | rewrite '\\$\\{ROOT\\}/storage/'` looks correct and does nothing,
because the text reaching the rewrite already carries the expanded path. The failure is invisible —
the rewrite reports success, the manifest applies, and the object keeps the value the rule was meant
to change. This bit a per-branch volume: the instance mounted the shared hostPath and looked healthy.

Pick one and make it structural: substitute **after** rewriting, so the rule sees the placeholder, or
write the rule against the expanded shape (`.*/storage/` rather than `\$\{ROOT\}/storage/`) so the
order cannot matter. Whichever is chosen, add a test that runs the pipeline in the order the caller
uses — a unit test on the unsubstituted input passes while the real path is broken.
