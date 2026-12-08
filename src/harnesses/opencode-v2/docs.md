---
title: "OpenCode v2"
description: "The OpenCode 2.x harness — plugin and config shapes, the v1 session-store migration, and the TUI surfaces ported alongside them."
---

# opencode-v2

Harness adapter for the **OpenCode 2.x** line. Selected with the root scalar:

```jsonc
// .devbot.project.jsonc
{ "harness": "opencode-v2" }
```

`harness` is the only enablement switch. A name in the `modules` map is ignored,
and every other directory under `src/harnesses/` is disabled while this one is
selected.

## Why a second module

OpenCode 2 replaced the plugin API outright. A V1 plugin returns one object of
tools and hooks; a V2 plugin default-exports `Plugin.define({ id, setup(ctx) })`
from `@opencode/plugin` and registers each hook on the domain that owns it.
V1 plugin implementations **do not run** on a V2 host, so `src/harnesses/opencode/`
cannot be reused by renaming files or config keys.

The v1 adapter therefore refuses a 2.x host (`_devbot_require_opencode_1x`), and
this one refuses a 1.x host (`_devbot_require_opencode_2x`). `_devbot_opencode2_bin`
resolves the 2.x binary: `OPENCODE2_BIN` if set, then a plain `opencode` on
`PATH` **when its `--version` reports 2.x**, then `~/.opencode/bin/opencode2`,
`~/.opencode/v2/opencode`, and `opencode2` on `PATH`. A 1.x `opencode` is never a
candidate — it belongs to the other harness.

## What differs from v1

| Concern          | v1                                            | v2                                           |
| ---------------- | --------------------------------------------- | -------------------------------------------- |
| Config file      | `opencode.jsonc`, `tui.json`                  | `opencode.jsonc` (same name, new key shapes) |
| Hooks            | V1 object returned from the plugin function   | `Plugin.define` + per-domain `hook()`        |
| Plugins key      | `plugin: [...]`                               | `plugins: [{ package, options }]`            |
| MCP key          | `mcp: { <name>: { enabled } }`                | `mcp.servers: { <name>: { disabled } }`      |
| Permissions      | `permission` object                           | `permissions` ordered array, last match wins |
| Agents           | `agent` map (`prompt`, `disable`)             | `agents` map (`system`, `disabled`)          |
| Providers        | `provider` (`npm`)                            | `providers` (`package`, `aisdk:` prefix)     |
| TUI parts        | project `tui.json` + `.opencode/tui-plugins/` | plugin package `exports["./tui"]`            |
| Instruction file | `AGENTS.md`, `CLAUDE.md` fallback             | `AGENTS.md` only                             |

Two behavioural traps carried from the V1→V2 migration: `external_directory` is
**allowed by default** in V2, so the seeded config adds an explicit rule to keep
V1 behaviour; and `lsp` is accepted but **inert** — V2 runs no language servers
and emits no diagnostics.

## Modules this harness provides natively

OpenCode 2.x ships a first-class `websearch` tool, so the devbot `websearch` module is **never
registered on this harness** — enabled or not. The module adds one MCP server pinned to one tool
(`web_search_exa`); a second search surface would only duplicate the built-in one while keeping its
schema and instruction block in every session. `init.sh` skips it in the MCP pass, retires an entry an
earlier init already wrote, and prints a `notice` saying why (`src/agentic/websearch/docs.md` carries
the same note from the module's side). Harnesses without a built-in search, Claude Code included, keep
the module.

## Deliberately not ported

These v1 files have no working v2 counterpart and are omitted rather than
shipped as dead weight:

- `lsp/intelephense.sh`, `lsp/reap.sh` — V2 runs no language servers.
- `strip_opencode_diagnostics.py` — V2 emits no diagnostics to strip.
- `tui.dist.jsonc` — V2 reads one global `~/.config/opencode/cli.json`; there is
  no project-local client config to seed.

## Skill names resolve to the id the host registered

A 2.x host resolves a skill by its **path-derived id** — the skill's directory
name, `reconcile-work` — and frontmatter `name:` is display-only. The native
`skill` tool looks the requested value up by id, so a display name
(`devbot:<skill>`) loads only where the host also happened to register it as an
id, and otherwise answers `Unable to load skill devbot:<skill>`. Dev-bot's
instructions write the display name, so the request has to be mapped.

`hooks/skill-name-resolver.ts` wraps the native tool at the call boundary: its
`execute.before` hook reads the mutable `input` and, when the requested value is
not an id the host knows, looks the skill up in the live list and rewrites
`input.id` to the id that resolves. The native tool then loads it unchanged —
permission assert, `files()`, content and metadata all still run inside the
host's own implementation.

`ctx.skill.list()` reports the skills registered for this location (`{ location,
data: Skill.Info[] }`, the shape `@opencode/client` types for `Client["skill"]`),
which is what makes an id already in the list safe to pass through untouched.

The decisions live in `skill-name-resolver-utils.ts` so they are testable without
a host:

- a request that is already a registered id is left untouched;
- an exact display-name match wins, and the bare id is preferred when a skill is
  registered twice (bare and namespaced);
- case differences and surrounding whitespace are tolerated, on names, ids and
  bare id segments alike;
- two registrations the wrapper cannot tell apart — the same display name, or the
  same bare segment under two namespaces, with no bare id between them — are left
  for the host to report rather than guessed between.

The hook fails open: a failure to list the skills (or any other unexpected error)
is logged to `hooks.log` and the request is left untouched, so the native tool's
own error still names the skill rather than the call being blocked.

## What a disabled module may take back

`opencode.jsonc` is seeded once and then the project's own, so a key inside it may be dev-bot's or
the project's — and the name proves nothing: a project may register its own server under a module's
name. `init.sh` therefore records every MCP key and plugin spec it writes in
`.opencode/.devbot-managed-mcps` (one `<kind>:<name>` per line), and `reset.sh` removes exactly the
entries that record names, leaving anything else in place with a notice. Both harnesses reach that
decision through `_devbot_prune_managed_entry` in `src/_shared/functions.sh`; nothing re-derives
ownership from a module's current declaration, which would orphan dev-bot's own entry the moment a
release changed its URL. An install that predates the record has none, so its entries stay — safe
residue rather than a guess.

## Directory ownership

Verified on a 2.3.0 host:

- **v2 auto-loads every directory under `.opencode/plugins/`.** Adding a
  `plugins` entry that names one registers the same plugin twice; the host keeps
  the first and fails the second with `Duplicate plugin ID`, which the TUI
  reports as a **failed** plugin. This harness therefore writes the shim
  directories and leaves `plugins` empty — `init.sh` also drops such entries
  from a config seeded before the rule held.
- **A symlinked plugin entry is skipped.** The entry must be a real file, so
  `init.sh` writes a small shim that re-exports the module's own source:
  `export { default } from "<DEV_BOT_ROOT>/src/harnesses/opencode-v2/hooks/x.ts"`.
  `import.meta.dir` inside the real module still resolves to the module, so
  there is one source of truth.
- **A nested project does not duplicate an ancestor's plugins.** Discovery walks
  every ancestor through the filesystem root, so a dev-bot project inside another
  dev-bot project sees the ancestor's `.opencode/plugins/` packages too. The host
  keeps the first registration and fails the second with `Duplicate plugin ID`,
  which the TUI reports as a **failed** plugin. Because a plugin's `setup(ctx)` is
  scoped to the session's location, the ancestor's copy serves the nested project
  as well; `init.sh` therefore leaves its own copy out when an ancestor supplies
  the same package (matched by the generated `devbot-<name>` manifest and the shim
  marker, never by directory name alone) and removes a copy an earlier run wrote.
  Trade-offs (the first two are warned about during init): the nested project runs
  the ancestor's toolkit build (the host would load it first anyway), follows it
  even when a part the newer build links is missing, and a parallel `devbot update`
  reinit can need a second pass before the ancestor's packages exist.

Both harnesses share `.opencode/plugins/`, and isolation comes from a
handover sweep rather than from separate directories:

- v1 writes `*.ts` files there; v2 writes `<name>/index.ts` directories.
- On init, v2 removes every symlink under `.opencode/` that resolves under
  `DEV_BOT_ROOT`, so a deselected v1 adapter's plugins cannot be auto-loaded.
- On init, v1 retires the `<name>/` directories whose `index.ts` carries the
  v2 shim marker (`_sweep_v2_plugin_dirs`). Retiring the `pty` package also drops
  `bun-pty` from `.opencode/package.json`, but only when it is named in
  `.opencode/.devbot-managed-deps` — the record an earlier v2 build wrote when it
  seeded that manifest, so a dependency the project declared itself is never
  touched.
- On init, v2 retires any shim package this build no longer ships
  (`_retire_stale_plugin_dirs`) and drops a `bun-pty` it recorded as its own
  (`_retire_pty_dependency`). The retired PTY extension is the case that
  exercises both.
- User files and `.opencode/opencode.json` are never touched; the manifest edit
  above is the single exception, and it is keyed on the v2 package being gone.

V1's `reset.sh` exits when it is not the selected harness by design, so the
incoming harness does the cleaning.

A package carries its parts as siblings: `index.ts` is the server entry, and
`tui.ts` / `rpc.ts` are linked only when they exist, because the host rejects a
package whose `exports` names a file that is not there. No shipped package has a
TUI or RPC part today; the linker keeps the capability for a module hook package
that grows one.

## Version support

`_devbot_require_opencode_2x` reads the resolved binary's `--version` and refuses
the 1.x line. It fails open on a missing binary and on an unparseable version,
and allows a source build reporting `0.0.0--<timestamp>`.

## Config migration

Both harnesses read the **same** `opencode.jsonc`, so a project that once ran
the v1 adapter already has a v1 document. `init.sh` converts it once, through
`lib/migrate_v1.py`, and leaves `opencode.jsonc.pre-v2.bak` beside it:

| v1                                              | v2                                               |
| ----------------------------------------------- | ------------------------------------------------ |
| `plugin` (strings and `[name, options]` tuples) | `plugins` (strings, or `{package, options}`)     |
| `permission` (object per tool)                  | `permissions` (ordered rules, last match wins)   |
| `agent` (`prompt`, `disable`, `variant`)        | `agents` (`system`, `disabled`, `model#variant`) |
| `provider` (`npm`, `options`)                   | `providers` (`package`, `settings`)              |
| `mcp.<name>` with `enabled`                     | `mcp.servers.<name>` with `disabled` (inverted)  |
| `lsp`                                           | dropped — v2 runs no language servers            |

Permission keys with no v2 action are dropped rather than mistranslated:
`list`, `todowrite`, `todoread`, `codesearch`, `doom_loop`, `lsp`.

## TUI parts

V2 keeps TUI plugins, but as a **part of a plugin package** mounted by the
terminal UI. opencode 2.3 validates the `./tui` default export as
`{ id: string, setup(ctx) }`; a module shaped any other way is rejected with
`Invalid V2 TUI plugin module` and shows up as a failed TUI plugin.

- A local plugin directory with **no** `package.json` is read through bare file
  names at its root: `index.ts` is the server part and `tui.ts` the TUI part.
- A package with only a TUI part belongs in the global
  `~/.config/opencode/cli.json`, not in a project config.
- opencode 2.3 still **applies** a project `.opencode/tui.json` if one exists,
  but v2 declares no project-local client config. The v1 seed re-declared
  `opencode-tabs@0.3.0` and three `./tui-plugins/*` paths, so `init.sh` retires
  exactly those entries and leaves the project's own additions alone.

**Shipped:** one — `hooks/herdr-pane-title/`. Its server part is deliberately
empty: it exists only to carry the `./tui` export, which is how a project-scoped
TUI plugin is delivered in v2. The TUI half keeps the pane's herdr border label
on the **root** session's title, the same behaviour the v1 harness gets from
`tui-plugins/herdr-pane-title/`. It is inert outside a herdr pane, and it reads
the 2.x context only, as verified on 2.4.1: `ui.router.current()` for the shown
session, `data.on("session.created" | "session.renamed", …)` for the title and
`data.on("session.deleted", …)` for deletion, with `data.session.get` supplying
the parent chain. The event carries the freshest title, so a generated title or a
rename is applied at once; 2.x publishes no route-change event, so a 5 s poll
compares the route only. That context has no `state`/`route`/`event` members —
those belong to the v1 TUI plugin API — and cleanup is the disposer `setup`
returns, so no interval can outlive the TUI it belongs to. The context slice,
the event fields and the test double are typed against the pinned host package
(`@opencode/plugin@2.4.1`), so `make typecheck` fails when a member, the route or
an event field it reads moves rather than leaving the plugin a silent no-op. The
PTY monitor that used to ship as the `./tui` part of the `hooks/pty/` package
was removed with the PTY extension itself; v2's shell tool covers the
long-running case without a sidebar. The package linker still supports a
`./tui` / `./rpc` part for a module that grows one.

**Retired:** `provider-ttft` — ported once, then dropped: 2.3's built-in
`opencode.prompt.footer` already renders `· 1.2 ttft` (and `tok/s`), both gated
by the `session.tps` CLI setting, so a second copy in the sidebar was noise.
`init.sh` retires the package an earlier build linked.

**Not ported:** `tui-defaults`. It was written against the pre-2.3 API
(`kv`/`slots`/`events`), which 2.3 no longer exposes, so linking it only produced
`Invalid V2 TUI plugin module` on every start. Its only job is seeding the
tool-details kv default, and 2.3 has no plugin-facing kv surface to seed.

### Sidebar blocks are plugins

Every built-in sidebar section is a bundled TUI plugin, so the lever is its id,
not a slot name:

| Built-in                   | Slot              | What it renders         |
| -------------------------- | ----------------- | ----------------------- |
| `opencode.sidebar.context` | `sidebar.content` | context percent + spend |
| `opencode.sidebar.todo`    | `sidebar.content` | the session's todo list |
| `opencode.sidebar.mcp`     | `sidebar.content` | MCP server state        |
| `opencode.sidebar.limit`   | `sidebar.content` | rate-limit windows      |
| `opencode.sidebar.footer`  | `sidebar.footer`  | location / branch       |

v2 takes terminal settings from the global `cli.json`. Disable one with a
`-<id>` directive in `plugins`; entries are processed in order, so the directive
has to come after anything that would re-enable it:

```json title="cli.json"
{ "plugins": ["-opencode.sidebar.context"] }
```

`plugin_enabled` is the **legacy `tui.json`** key: it no longer reaches the
plugin list from `cli.json`, which is why dropping the block needs the directive
form. The v1 ids (`internal:sidebar-context`) match nothing on 2.3.

Third-party TUI plugins have the same requirement: `opencode-tabs@0.3.0`
exports `{ id, tui }` and registers through `api.slots`, so it cannot load on
2.3, and 2.3 ships session tabs natively (`tabs.*` in `cli.json`).

## Session store refresh

`migrate-sessions.sh` mirrors the 1.x session store into 2.x. The two stores are
parallel — 1.x writes `session`/`message`/`part`, 2.x reads
`session_v2`/`session_message` — so a host switch otherwise shows an empty list.

| Flag            | Effect                                         |
| --------------- | ---------------------------------------------- |
| (none)          | drop migrated 1.x rows, re-copy them           |
| `--only-pinned` | touch only the pinned sessions                 |
| `--purge`       | wipe the whole 2.x store first (always total)  |
| `--backup`      | copy `opencode.db` **and `-wal`/`-shm`** aside |

Pinned sessions live outside the database, in
`~/.local/state/opencode/session.json` (`{"pinned": [...]}`) — that is the file
`--only-pinned` reads.

TUI **tabs** live in `~/.local/state/opencode/kv.json` under
`opencode-tabs:tabs:v1:<projectID>::`. They are not session data and are not
migrated: a switch shows no tabs because the 2.x project id differs, not because
the state was lost — the old entries are still in `kv.json`.

### What a 2.x message needs

The migration was rebuilt against a live host. A single message that fails to
decode makes the whole session unopenable, so every field matters:

- `model` is **required** on an assistant message; most 1.x messages carry none,
  so the session's model is the fallback.
- `variant` is omitted unless chosen — `null` fails.
- `finish` is a required enum; a 1.x message with no step-finish part has none.
- `reasoning` needs `native` and `time`; `tool` entries vary by status and are
  replayed as text instead.

Verify on a **copy** with `XDG_DATA_HOME` pointed at it, then
`opencode2 session export <id> --standalone` per session.

## Stats and prune

Both work on a 2.x host:

- **Stats** (`stats.sh` / `stats.py`) reads `session_v2` + `session_message`.
  2.x records assistant steps there and tool calls as `content` entries of
  `type == "tool"`. `session_v2` also holds 1.x rows, so the adapter filters on
  `version like '2.%'` — without it the report counts v1 sessions. The recorded
  per-message `cost` is kept unless it exceeds what the model catalogue's own
  rates allow by 100×, which is how one provider's per-token/per-million scaling
  error is caught; the envelope's `cost_corrected` counts the rows replaced.
- **Prune** (`devbot prune`) resolves `opencode2` for this harness. The
  `session list --format json` payload is identical on 1.x and 2.x
  (`id`, `title`, `updated` in ms), so the shared deletion path works unchanged.

## V2 plugin API, as verified

Taken from `@opencode/plugin@2.3.0`'s own type definitions and
<https://opencode.ai/docs/build/plugins/>. The v1 adapter's six plugin keys map
like this:

| v1 key                               | v2 registration                                | notes                                                |
| ------------------------------------ | ---------------------------------------------- | ---------------------------------------------------- |
| `event` (returned)                   | `ctx.event.subscribe({ signal })`              | async iterable; abort in the cleanup `setup` returns |
| `tool.execute.before(input, output)` | `await ctx.tool.hook("execute.before", event)` | ONE mutable event                                    |
| `tool.execute.after(input, output)`  | `await ctx.tool.hook("execute.after", event)`  | discriminated on `event.status`                      |
| `chat.params(input, output)`         | `await ctx.session.hook("context", event)`     |                                                      |
| `shell.env(input, output)`           | `await ctx.shell.hook("create.before", event)` | `event.env` is mutable                               |

Tool hook event shapes (`dist/promise/tool.d.ts`):

```ts
"execute.before": {
  tool: string
  readonly sessionID: Session.ID
  readonly agent: Agent.ID
  readonly messageID: SessionMessage.ID
  readonly id: Tool.CallID
  input: unknown            // mutable; v1 called this output.args
}
"execute.after": { ...same readonly fields, input } &
  ({ status: "completed"; result: Tool.Result } | { status: "error"; error: Tool.Error })
```

`ShellCreateBefore` carries `command`, `cwd`, `timeout`, `shell`, `env`.
`ctx.location.directory` replaces v1's `directory`; `ctx.location.project`
replaces `project`; `ctx.options` replaces the plugin-options argument.

### What the event stream actually publishes

The adapter's manifest vocabulary is the semantic one (`file.edited`,
`session.idle`, `session.error`, …), but a 2.x host names and shapes its events
differently. These are the mappings `hooks/on-hooks.ts` performs, each verified
against `@opencode/client`'s `V2Event` union and the 2.3.0 binary:

| Manifest event    | V2 source                                        | payload          |
| ----------------- | ------------------------------------------------ | ---------------- |
| `file.edited`     | **derived** from the `edit`/`write`/`patch` tool | `{ file }`       |
| `file.edited`     | `file.edited` event, when a host emits one       | `data.file`      |
| `session.created` | `session.created`                                | `data.sessionID` |
| `session.idle`    | `session.idle`                                   | `data.sessionID` |
| `session.error`   | `session.execution.failed` (v1: `session.error`) | `data.error`     |

Two things had to change for file hooks to run at all (audit-01 FAIL-1):

1. **Payloads live under `data`, not `properties`.** Reading `properties` alone
   yields `{}` for every V2 event, which is indistinguishable from a host that
   publishes nothing.
2. **The file event is derived from the tool call.** A 2.x host does not publish
   `file.edited` for a tool-mediated write, and `filesystem.changed` only exists
   for paths registered with the experimental `/api/fs/watch` endpoint — so
   there is no general file event to wait for. `execute.before` records whether
   each target of `edit`/`write`/`patch` already exists (which classifies the
   write as `add` or `change`, replacing the old `file.watcher.updated` pairing)
   and `execute.after` schedules the dispatch on a completed call.

The adapter still accepts `file.edited`, `file.watcher.updated` and
`filesystem.changed` when a host does publish them; the per-file debounce and
the rewrite-echo tracker collapse the duplicates into one run.

`ctx.event.subscribe` now logs the first event of each type at `info`, warns on
a file event with no path, and logs a subscription that ends for any reason
other than the abort — an adapter that has gone blind must not look idle.

### Still to establish before porting the hooks

Nothing outstanding for the event domains above: the `session.hook("context")`
event carries `agent`, and `Tool.Result` is read through `resultText()` /
`result.metadata.exitCode`.

The three manifest-declared V1 **plugin** hooks differ in where their behaviour
lives on this host, and the adapter says which is which once in `hooks.log`:

- `agent-communication-idle` **runs as a v2 package** — the module's
  `hooks.json` names `.opencode/plugins/agent-communication-idle` (via its
  `v2CoveredBy` key), and the adapter logs it at info as relocated;
- `agent-communication-wait-nudge` is a **harness-owned package with no V1
  counterpart**. It hooks the host's own `experimental.idle` pass and steers a
  synthetic message back when a turn ends on a turn-ender with nothing behind
  it: the `background` list says whether a wait is still running, and the
  message's own tool parts whether a delegation is. Input
  admitted by that hook runs in the same execution, so the session never
  reaches the idle state a separate turn would have to be woken from; the
  handler swallows its own failures rather than break the turn;
- `auto-recover` and `watchdog-silent-stall` have **no v2 implementation**: a
  V1 plugin factory does not run under v2, and nothing replaces them, so the
  adapter warns, naming both. On this host a transient provider error is
  therefore not recovered from and a stalled session is not nudged — porting
  them is outstanding work, not a configuration problem.

## Operational notes

### `@opencode/plugin` is host-provided, not installed

The hooks import `@opencode/plugin` at runtime, but the module is deliberately
**not** installed into `.opencode/node_modules`. The 2.x host ships its own copy
and resolves the import itself; installing the package would drag in its full
dependency graph for no runtime benefit (the PTY extension that needed `bun-pty`
is retired, so no plugin dependency is installed at all today). The consequence is that an
out-of-host consumer — `tsc`, an editor, a standalone test that imports
`hooks/on-hooks.ts` — cannot resolve the module. If that ever becomes necessary,
add it as a dev dependency of the harness module rather than to
`.opencode/package.json`.

### Restart the service after updating dev-bot

`devbot` launches `opencode serve --service`, a long-lived daemon that outlives
individual sessions. Plugins are (re)loaded per session, so hook changes take
effect on the next launch — but **host** code does not: a daemon started before
a `devbot update` keeps running the older binary until it is restarted. When
hook behaviour does not match the source, check the daemon's age first
(`ps -o lstart= -p <pid>`) against the install's newest commit, then restart the
service.
