---
date: 2026-11-19
keywords: ["harness-assets", "skills", "init", "storage", "modules"]
see: ["learnings/20261120145600-pinned-fetch-artifact-names-its-own-ref.md"]
---

# Module skills provisioning is machine-wide; init only wires

`devbot install` / `devbot update` run every module's `install.sh` / `update.sh`
with `--all` (`_install_modules` in `src/_shared/functions.sh`), so a module's
`storage/<module>/skills` fetch happens machine-wide regardless of which project
enables the module. `devbot init` / `reinit` runs only `init.sh` and never
`install.sh`.

A project that enables a storage-backed module (`sentry` and `signoz` declare
`{devbot-root}/storage/<mod>/skills` in their `harness-assets.json`) therefore
linked nothing and printed, on every reinit, forever:

```
⚠⚠  WARN:  sentry: skills not found at …/storage/sentry/skills — skipping
```

The warning was accurate but unrecoverable: reinit could not fetch, and its text
named the missing path rather than the remedy (`devbot update`).

## Fix landed in PR #137

`sentry` / `signoz` `init.sh` fetch on demand when the directory is missing or
empty and the project enables the module (`--if-missing`), while `update.sh`
keeps its always-re-fetch semantics and `install.sh` keeps skip-when-present.
The harness-side warning in `_devbot_link_harness_assets` is unchanged and now
fires only when the fetch itself failed.

## "init only wires" is now "init wires and self-heals"

The aws module (2026-11-20) extends the same pattern to a downloaded _file_: `init`
fetches the agent rules when the stored artifact does not name the current pin, so
`init.sh` now performs an on-demand fetch for a storage-backed artifact rather than
refusing to. Treat `init` as a legitimate fetch point whenever its output depends on a
`storage/` artifact — see the `see` link for the pin/transaction rules that make it safe.
