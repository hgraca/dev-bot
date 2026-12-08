---
date: 2026-11-09
keywords: ["javascript", "tailwind", "responsive", "state", "accessibility"]
---

## `hidden sm:inline` text cannot carry a mobile-only state change

An "it was copied" state was shown by swapping a button's text inside `hidden sm:inline`, while the icon stayed the same. On a phone the text is hidden, so the button gave no feedback at all — its sibling, which swapped the icon, worked. When a state must be visible at every breakpoint, change an element that exists at every breakpoint: swap the icon and the accessible name (`aria-label` "Copied"), and treat the text as desktop decoration. The same rule applies to any hover-only or desktop-only affordance.
