---
date: 2026-11-25
keywords: ["shell", "zsh", "word splitting", "history modifier", "bsd sed"]
aliases: ["did not match any file(s) known to git", "unknown revision c:composer.json"]
---

## zsh does not word-split $VAR and treats "$var:x" as a history modifier

In zsh, `git commit -- $FILES` passes the whole list as one argument (no word splitting), so git reports one long pathspec that "did not match any file"; use an array, `${=FILES}`, or `git diff --name-only -z | xargs -0 git add --`. `"$c:composer.json"` is parsed as `$c` with the `:c` modifier, giving `<sha>omposer.json`; write `"${c}:composer.json"`. On macOS, BSD `sed` basic regex has no alternation operator, so an alternation inside a group silently changes nothing — use Python or perl for such replacements. Commands pasted from a chat can also be hard-wrapped by the terminal, splitting a flag from its argument; give long commands as backslash-continued short lines.
