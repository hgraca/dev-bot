---
date: 2026-09-27
keywords: ["devbot", "visual-verification", "designer", "screenshots"]
trigger-on: ["generated-deck-visual-check", "visual-verdict-delegation"]
---

## A generated deck or document cannot be verified numerically — render it and give the verdict to a vision-capable agent

When a visual artefact is built programmatically (pptx, docx, html), geometric checks prove only that nothing is out of bounds. Shape-bounds arithmetic, text-density heuristics and style properties are not a visual verdict, and treating them as one is how a deck ships with a mis-labelled arrow, a stray word wrapping a row out of line, or green/red colour-coding that reads as a value judgement. Export the artefact to images and delegate the review to @Designer with the absolute folder path — a text-seeded subagent cannot see images pasted into the transcript, so the files must exist on disk. Practical notes: ask for 1920x1080 exports, because at roughly 720x405 the reviewer cannot judge small type and has to fall back to reading the file's geometry instead of the picture; and repeat the pass after layout changes, not only after content changes. `qlmanage -t` hangs on pptx on macOS, so have the human export from PowerPoint. Worth asking the reviewer explicitly whether any _new_ damage appeared from your geometry edits — the fixes are as likely to break something as the original layout was.
