---
date: 2026-11-07
keywords: ["pine", "parity", "atr", "request-security", "daily-features"]
aliases: ["pine port", "python research", "slope units", "age filter"]
---

## Porting a Python daily-feature filter to Pine: three units traps

When a Pine gate is calibrated against a Python research engine, copy the exact feature definitions, not the nearest Pine built-in:

- **ATR**: the Python's `DATR` is a 20-period _simple_ average of true range. `ta.atr(14)` is a Wilder 14 — a different scale, so a slope threshold expressed in ATR units (`(sma200 - sma200[20]) / atr`) drifts and filters the wrong trades. Use `atrv = ta.sma(ta.tr, 20)` and divide by `atrv[1]` (the last completed bar).
- **Feature age**: a `var` that records when a state _first_ armed goes stale across a long trend (the age grows to thousands of bars). If the research's age is the time since the current pattern's confirmation/pivot, derive it from the pivot time — `(time - tHL) / 3600000` — not from the first transition.
- **Off-by-one**: inside `request.security(..., lookahead_on)` read `close[1]` / `atr[1]` (the last completed daily) and sum exactly the completed windows. `close[0]` is the forming bar and shifts every derived value; using it in a 20-bar sum silently changes the efficiency ratio.
