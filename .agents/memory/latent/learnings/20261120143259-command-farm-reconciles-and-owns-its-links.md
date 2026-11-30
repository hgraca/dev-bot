---
date: 2026-11-20
keywords: ["devbot", "symlink", "farm", "ownership", "pruning"]
aliases: ["command farm reconciles now", "link ownership predicate", "foreign link survives"]
supersedes: ["learnings/20261029133938-command-rename-leaves-stale-farm-links.md", "learnings/20261015002000-01-devbot-command-symlink-test-module-list.md"]
---

# The command farm reconciles, and only prunes links it owns

`_link_commands` (`src/tools/devbot-cli/functions.sh`) now mirrors `_link_skills`: it accumulates the
names a module wants, then prunes every link in `<devbot_dir>/commands/` whose target resolves
into that module but was not wanted — including a link left dangling by a directory that was deleted
outright, which the old `[[ ! -d ]] && return` short-circuit skipped. `_unlink_commands` does the same
for a disabled module, and `_link_modules` calls it beside `_unlink_agents`.

## One predicate decides ownership

`_link_is_owned_by <target> <dir> [dir-real]` is used by all four paths — the command and agent link
phases and both prune phases. It rejects any target containing `..` before the prefix comparison. That
guard is not cosmetic: a recorded target like `<module>/commands/../../outside/x.md` passes a plain
prefix check while pointing outside the module, so without it one module can replace or prune a foreign
link, or a user's own. It also compares both the logical and the physically-resolved directory, because
`_link_target_path` resolves through `pwd -P` while `DEV_BOT_ROOT` may be a symlinked path.

## What remains true from the older note

`devbot reinit` is still the way to rebuild a farm the harness-side reset owns, and auto-reinit is still
keyed on the config hash. What no longer holds: a rename or removal leaving a stale link behind, and the
coverage gap in `devbot_tests.bats` — that test now derives its module list from
`src/*/*/commands` (skipping modules the fixture disables) instead of a literal list that silently
omitted modules, including the one being added.

## The farm is flat and colon-named

Each link is `<devbot_dir>/commands/devbot:<id>.md`, the frontmatter name verbatim: both hosts read
the command from that name, so the flat colon file is `/devbot:<id>` on opencode 2.x and claudecode
alike. A name that is not `devbot:<id>` — missing prefix, empty id, a space — is refused with a
warning rather than landed at top level in the user's own namespace. The pre-colon
`<devbot_dir>/commands/devbot/` category dir is retired module by module: each pass prunes the links
it owns plus any link resolving into the install root (its module may be gone), then `rmdir`s it, and
one warning per init names whatever survived — a link recorded against an older install root or a
user's own file, neither of which the farm may delete.

## Testing note

`link_commands_tests.bats` covers link, relink, prune, foreign-link survival, real-file survival, the
disabled path, sibling-prefix scope, the `..` escape, the id-shape guard and the legacy retirement
(dangling orphan, install-owned orphan, surviving foreign link, one warning per run). Its prune assertions use `[ -L ]`, never
`[ -e ]` — see `shell/20261120143259-dangling-symlink-e-test-passes-vacuously.md`.
