---
date: 2026-12-19
keywords: ["git", "fixup", "amend", "reword", "editor"]
aliases: ["git commit --fixup=amend", "git commit --fixup=reword"]
trigger-on: ["git-fixup-amend", "git-commit-fixup"]
---

## `git commit --fixup=amend:<sha>` opens an editor; `--no-edit` makes it non-interactive

`git commit --fixup=amend:<sha>` and `--fixup=reword:<sha>` launch the message editor, so in a non-tty agent session they fail (`error: there was a problem with the editor` / `Standard input is not a terminal`). Pass `--no-edit` for `amend:` to get the `amend! <target subject>` commit with the target's message kept — it accepts a pathspec and records content. Neither form accepts `-m`/`-F` (git: `options '-m' and '--fixup:amend' cannot be used together`), and `reword:<sha>` also refuses any pathspec (`reword option of '--fixup' and path 'x' cannot be used together`) because it carries an empty tree — it only exists to edit the target's message, so leave it to an interactive `git commit --fixup=reword:<sha>`. Plain `--fixup=<sha>` takes no editor and does accept `-m`, which becomes the fixup commit's body.
