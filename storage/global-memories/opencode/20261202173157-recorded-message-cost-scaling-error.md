---
date: 2026-12-02
keywords: ["opencode", "cost", "token-usage", "model-catalog", "stats"]
aliases: ["inflated cost", "cost per token vs per million", "stats cost wrong"]
---

## opencode records per-message `cost` with a per-token/per-million scaling error for some providers

A message in one `cortecs/kimi-k3` session stored `cost: 47979.0` for ~83k tokens of a model the catalogue prices at $3/$15 per million (≈ $0.42), so any consumer that trusts the recorded figure reports six-figure totals: dev-bot's 30-day shell cost read $71,257.84 against a true $32.95. Keep the recorded cost — it is the only per-model number there is — but bound it against `~/.cache/opencode/models.json` (`provider.models.<id>.cost`, per million) and substitute the catalogue arithmetic when it exceeds the ceiling by a wide factor (100× worked: real overruled ratios were 6e4–1.4e5, while no legitimate row exceeded 1.000). Two traps: keep a **published zero** rate (260 models price one kind at 0 — free cache reads — and dropping it charges those tokens at the input rate), and count the correction across **every** row, not only rows that called tools.
