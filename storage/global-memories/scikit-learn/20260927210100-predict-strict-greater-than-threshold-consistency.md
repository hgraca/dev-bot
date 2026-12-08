---
date: 2026-09-27
keywords: ["scikit-learn", "predict", "threshold", "recall", "precision"]
trigger-on: ["sklearn-threshold-sweep", "sklearn-confusion-matrix-consistency"]
---

## `predict()` compares strictly greater than 0.5, so a `>= d` threshold sweep disagrees by one sample

For a binary classifier `model.predict()` is equivalent to `predict_proba(...)[:, 1] > 0.5` (strict). A hand-written threshold sweep that uses `>= d` counts any sample sitting on exactly 0.500000 as positive, so it reports one false positive more than the confusion matrix built from `predict()`. The symptom is two numbers that should be identical showing up as different claims — here "12 unnecessary alerts" on one slide and "13" on the next, at the same threshold and the same missed count. The derived precision disagrees with `classification_report` for the same reason, which is the quieter half of the bug. Fix by matching `predict()` semantics everywhere: strict `>`, with `missed = ((y == 1) & (proba <= d)).sum()` and `false_alarms = ((y == 0) & (proba > d)).sum()`. Then re-derive every count that was copied by hand out of the old table, because a single threshold change shifts all rows at or above it.
