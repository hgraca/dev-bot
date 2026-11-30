---
date: 2026-11-25
keywords: ["devbot", "bin/up.sh", "sourcing", "bats"]
---

# Sourcing `bin/up.sh` executes a full start, module scripts included

`bin/up.sh` installs its ERR trap inside a `BASH_SOURCE == $0` guard, but `main "$@"` sits **outside** it — so `source bin/up.sh` from a shell runs the whole start: docker services, external-module sync, every enabled module `up.sh` (one accidental source took 37 s and started containers). The BATS suite never trips on this because every test copies the script through `sed '/^main "\$@"/d'` before sourcing it. When debugging the probe or any `main()` path by hand, do the same: make a stripped copy in a scratch root and source that — never `source` the tracked file. Symptom of the mistake: `_header_1 "DevBot Up"` output and containers appearing from a command you expected to be a read-only probe.
