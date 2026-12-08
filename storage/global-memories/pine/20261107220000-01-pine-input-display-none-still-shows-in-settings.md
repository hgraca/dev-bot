---
date: 2026-11-07
keywords: ["pine", "input", "display-none", "tradingview-settings"]
aliases: ["hidden inputs", "settings dialog", "display.none"]
---

## `display=display.none` does not hide a Pine input from the Settings dialog

An `input.*(..., display=display.none)` still appears in TradingView's Settings → Inputs tab. The `display` parameter controls only where the input's _value_ is echoed (status line, Data Window, price scale); the input widget itself is always rendered. A script whose every input is `display.none` is therefore fully editable in Settings — do not report its inputs as hidden or "code-only" without checking the dialog. To actually grey an input out, drive `active=false` from another input; Pine v6 has no "hide from the Settings tab" value.
