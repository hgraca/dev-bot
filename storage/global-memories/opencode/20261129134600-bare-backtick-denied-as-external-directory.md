---
date: 2026-11-29
keywords: ["opencode", "permission", "external_directory", "backtick", "shell"]
aliases: ["external_directory false positive", "command rejected for no reason"]
---

## A stray backtick in a shell command makes the permission layer deny it as external_directory

A shell command containing an odd, unpaired backtick — a grave accent — is rejected by the harness permission layer with a `permission.rejected` error whose message is `Permission denied: external_directory`, even when every path it touches is inside the workspace: the parser reads the stray backtick as the opener of a command substitution, resolves what follows as a path, and denies that path. It reproduces with no git and no external directory involved:

```text
printf 'a\n' | grep -nE "(`)"   ->  permission.rejected: external_directory
printf 'a\n' | grep -nE "(x)"   ->  runs normally
```

The tell is that rejection for a command you can see touches nothing outside the project. The fix is to rewrite the pattern so no bare backtick appears — drop it, build the character class from a variable, or use `grep -F` for a literal match. Retrying fails identically, and routing the command through a wrapper is circumvention: the refusal is a parse artifact of a badly formed command, so the command is what must change. The common accidental source is one backtick inside a `grep -E` alternation, as in a pattern that lists heading, bold and code-span alternatives — markdown notes about grep syntax are where it happens. The same trap reaches `prettier`: a lone backtick inside inline code makes the formatter swallow the following spaces, so a note containing one must put its examples in a fenced block instead.
