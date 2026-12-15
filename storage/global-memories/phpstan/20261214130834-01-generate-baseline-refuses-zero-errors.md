---
date: 2026-12-14
keywords: ["phpstan", "baseline", "generate-baseline", "allow-empty-baseline"]
trigger-on: ["phpstan-baseline-regenerate", "generate-baseline-empty"]
---

## PHPStan `--generate-baseline` refuses to write when there are zero errors

Running `phpstan analyse --generate-baseline` when the analysis finds no errors exits non-zero with "No errors were found during the analysis. Baseline could not be generated." and writes nothing — so a make target that deletes the tracked baseline file before regenerating leaves the working tree with a missing included baseline and a broken next run. Pass `--allow-empty-baseline` to make an empty generation succeed (it writes `parameters:\n\tignoreErrors: []`), and drop any pre-emptive `rm` of the baseline: the config loader excludes the included baseline path from the analysis run that regenerates it and the generator overwrites the file wholesale, so the remove buys nothing and only turns the refusal into data loss.
