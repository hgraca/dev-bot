---
date: 2026-09-27
keywords: ["jupyter", "jupytext", "notebook", "verification"]
trigger-on: ["notebook-authoring", "jupytext-percent-format"]
---

## Author notebooks as a jupytext percent-format .py plus a tiny builder so the code can actually be run and tested

Hand-editing `.ipynb` JSON for a long notebook is error-prone, produces unreadable diffs, and — worst — the code is never executed until a human opens it, so the first person to find an error is the user. Keep the notebook as a plain `.py` using `# %%` for code cells and `# %% [markdown]` for markdown cells (markdown lines prefixed with `# `), plus a roughly sixty-line builder that splits the file on the markers, strips the comment prefix from markdown, and writes nbformat 4 JSON with `nbformat_minor: 5` and a unique `id` per cell. Two payoffs: the source is real Python, so the language server checks it and you can run it end-to-end before hand-over; and every change is an ordinary code edit instead of JSON surgery. Verify by executing the source in-process — `exec(compile(src, "nb", "exec"), ns)` — and asserting on the resulting namespace; set `MPLBACKEND=Agg` first so plotting calls do not block. That is how a dtype bug that would only have surfaced in Colab was caught before delivery. After building, assert unique cell ids, no empty cells, and that no cell exceeds a sane size.
