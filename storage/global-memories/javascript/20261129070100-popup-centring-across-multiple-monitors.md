---
date: 2026-11-29
keywords: ["javascript", "window.open", "popup", "multi-monitor", "screen"]
trigger-on: ["popup-centring-multi-monitor", "window-open-left-top"]
aliases: ["second monitor popup off-centre", "screen.availLeft"]
---

## Centring a popup across monitors: `availWidth` is one screen, `left`/`top` are desktop coordinates

`window.open(url, name, 'left=…,top=…')` places the popup in **virtual-desktop** coordinates measured
from the primary screen's top-left, while `screen.availWidth`/`availHeight` describe **one** screen — the
one the window is on. Centring with `(availWidth - width) / 2` therefore lands the popup on the primary
monitor as soon as a second one exists, which the user reports as "the popup is not centred" right after
plugging in a monitor.

Drop any `Math.max(0, …)` clamp as well: a monitor placed left of or above the primary one has negative
coordinates, and the clamp silently pins the popup to the desktop origin.

Centre inside the screen's own origin, and fall back to the window when the browser does not report it:

```js
const hasOrigin = Number.isFinite(screen.availLeft) && Number.isFinite(screen.availTop);
const area = hasOrigin
  ? { x: screen.availLeft, y: screen.availTop, w: screen.availWidth, h: screen.availHeight }
  : { x: window.screenX, y: window.screenY, w: window.outerWidth, h: window.outerHeight };
const left = Math.round(area.x + (area.w - width) / 2);
const top = Math.round(area.y + (area.h - height) / 2);
```

`availLeft`/`availTop` are non-standard but present in Chrome and Firefox; elsewhere the window fallback
applies, which is still correct because the window is always on the screen the person is looking at.
