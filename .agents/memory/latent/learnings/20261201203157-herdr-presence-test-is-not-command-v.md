---
date: 2026-12-01
keywords: ["herdr", "installer", "PATH", "HERDR_INSTALL_DIR", "boot"]
aliases: ["command -v is the wrong presence test", "off-PATH install", "re-installs every boot"]
---

# herdr's presence test is not `command -v`

The herdr installer lands its binary in `${HERDR_INSTALL_DIR:-$HOME/.local/bin}`, and on many
machines that directory is **not** on `PATH` — the installer warns about it and never edits the
shell. So `command -v herdr` answers "missing" for a fully working installation, and every consumer
that used it decided wrongly: `_herdr_install` re-downloaded ~29 MB on every boot, `_herdr_update_binary`
re-installed instead of running `herdr update` (a second download in the same boot, `auto_update`
defaulting to true), and the config merge silently skipped its `config check` and `server
reload-config` because it invoked the bare name.

The fix is one resolution order, used by everything that needs to know whether herdr is there:
`HERDR_BIN_PATH` (authoritative when set — herdr sets it inside panes) → `PATH` → the installer's
landing dir. In the crate: `_herdr_binary` (module) is the resolver, `_herdr_installed` delegates to
it, `_devbot_resolve_herdr` (shared) is the boot-side twin that also exports the path, and the config
merge, the updater and the boot launcher all go through one of the two.

## Why it was non-obvious

The absent-binary branch hid the bug: after installing, the boot exported `HERDR_BIN_PATH` and handed
over correctly, so the only symptom was the silent re-download — invisible unless you watch the
network or the installer's own output on a second start. Any "is X installed?" check has to answer the
same question its consumer asks; `command -v` answers a narrower one than "the installer placed it".
