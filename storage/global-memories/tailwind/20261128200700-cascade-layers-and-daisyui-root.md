---
date: 2026-11-28
keywords: ["tailwind", "css", "cascade-layer", "daisyui", "scrollbar-gutter"]
aliases: ["@utility loses to unlayered rule", "focus ring not removable", "scrollbar-gutter has no effect"]
---

## Tailwind 4 `@utility` lands in a cascade layer, and an unlayered rule beats it

A `@utility` compiles into the utilities layer, so a plain unlayered rule of *lower* specificity still wins: `:focus-visible { outline: … }` written at the top level of the stylesheet defeated `.field { outline: none }` and `.field:focus-visible { outline: none }`. The fix is to express the intent in the unlayered rule (`:focus-visible:not(.field)`) rather than to raise specificity. The same trap has two companions worth knowing: daisyUI sets `scrollbar-gutter` and other page properties on `:root`, so a `html` selector loses a specificity tie — use `:root` and place it after; and `scrollbar-gutter: stable` reserves nothing on an element that is not a scroll container, so `overflow-y: scroll` (or equivalent) must accompany it for a short page to keep the same width as a long one.
