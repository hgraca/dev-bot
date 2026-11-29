---
date: 2026-10-23
keywords: ["devbot", "guards", "force-push", "sudo", "heredoc"]
aliases: ["guard blocked my command", "force push is prohibited", "sudo requires approval"]
---

## Project guards match the command text, including heredoc bodies

A project's `guards` in `.devbot.project.jsonc` are regexes applied to the command string, so they also match text inside a heredoc or a Python script passed to `bash -c` — writing "sudo chown …" or "git push --force" as _data_ blocks the whole command. A project's list is its own; the shipped dist configs carry the `rm -rf`, `sudo` and `kubectl` rules, and the git force-push check is not a config regex at all but a token scan in `guards.ts` (see the note on matching force-pushes by tokens).

Write the file with the `write`/`edit` tools instead of a shell heredoc when its content must contain those strings, then run a plain command on it. Do not route around a guard by another command that achieves the same effect — surface it and ask. A force push that is genuinely needed is not an exception to that: it goes through the `git-force-push` tool when the project sets `workspace.allow_force_push`, and to the human otherwise.
