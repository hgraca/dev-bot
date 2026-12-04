---
date: 2026-12-04
keywords: ["shell", "perl", "in-place-edit", "positional-parameters"]
aliases: ["perl -pi ate $1", "scripted edit emptied a variable"]
trigger-on: ["perl-inplace-substitution"]
---

## `perl -pi -e 's/…/"$1"…/'` expands `$1` in the replacement — and a scripted edit is still a code change

Rewriting a bash line with a scripted edit and putting the shell variable into the replacement text silently destroys it: in `perl -pi -e 's/^  local wt="\$1" rows.*$/  local wt="$1" rows …/'`, the `$1` in the **replacement** is perl's first capture group, not the bash text, so the file ended up with `local wt=""`. The function then matched every container whose working directory was absolute and could stop another checkout's stack. The `\$1` in the pattern is escaped; the `$1` in the replacement is not, and perl warns about neither.

Escape `$` in the replacement (`\$1`) or avoid a scripted edit for text containing shell expansions. More generally, treat a mechanical edit as a real code change: re-run the suite after it. Here the module's own test caught the empty value immediately — but only because it ran after the edit, which it had not, so the defect reached the pull request and an external reviewer caught it instead.
