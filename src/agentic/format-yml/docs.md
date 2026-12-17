---
title: "Format YML"
description: "YAML formatting via prettier."
skills: ["format-yml"]
hooks: ["format-yml"]
tools: ["format-yml"]
---

Auto-formats `.yml` and `.yaml` files on save via prettier with 2-space indentation.

## How it works

The `on-file_edited` hook fires when a `.yml`/`.yaml` file is saved, runs prettier, and writes the formatted output back.

A run uses the project's prettier configuration when it declares one — a `.prettierrc*`, a `prettier.config.*`, or a `prettier` key in `package.json`. A project that declares none is formatted with the config dev-bot ships (`src/_shared/prettier.default.json`, currently prettier's own defaults), so `--check` reports instead of failing with `no prettier config`. The flip side is that a project formatted by something else and without a prettier config (Biome, say) is now formatted too; disable this module (`"format-yml": false` under `modules` in `.devbot.project.jsonc`) to opt out. A missing prettier or node is never an error: the file is skipped with a warning.

`install.sh` installs prettier globally via npm when it is absent; `update.sh` installs it if missing, otherwise updates it.

## Configuration

A project that declares prettier gets its own settings, apart from the parser and print width dev-bot pins on the command line, and its `.prettierignore` is honoured — the `.agents/` workspace is always formatted. Without a declaration dev-bot's defaults apply. Nothing needs adding to `opencode.json`.

Pass the files you mean: a **directory** argument is swept recursively, formatting every `.yml`/`.yaml` under it that `.prettierignore` does not exclude, skipping dev-bot's excluded directories (`.git`, `no-vcs`, `node_modules`, `storage`, `tests`, `vendor`, `__pycache__`, `.opencode`, `.ai`, `graphify-out`). Formatting is prettier's, so a file that drifted from the project style is rewritten whole — expect wide diffs on a file that has not been formatted before.

## See also

- [Format MD](/modules/agentic/format-md)
- [Format JSON](/modules/agentic/format-json)
