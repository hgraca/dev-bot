---
date: 2026-11-03
keywords: ["react", "jsdom", "radix", "testing-library", "resizeobserver"]
aliases: ["ResizeObserver is not defined", "hasPointerCapture is not a function"]
---

## jsdom needs three polyfills before Radix will mount

A Testing Library suite on `environment: 'jsdom'` dies the moment a Radix primitive renders: `ResizeObserver is not defined` out of `@radix-ui/react-use-size`, which every Checkbox, Select and DropdownMenu pulls in. The stack points into `node_modules`, so the failure reads like a broken library rather than a missing browser API.

Add all three in the setup file before any test renders:

- `ResizeObserver` — a no-op class through `vi.stubGlobal`. Radix measures triggers on mount.
- `Element.prototype.hasPointerCapture` / `setPointerCapture` / `releasePointerCapture` — `Object.assign(Element.prototype, {...})`; Radix calls them on pointer interactions.
- `Element.prototype.scrollIntoView = vi.fn()` — jsdom has no layout engine and throws.

Do not reach for `happy-dom` to dodge this: it lacks other APIs the same primitives use, and the failure moves rather than disappears. The cost is a 15-line setup file that makes the whole Radix surface testable.
