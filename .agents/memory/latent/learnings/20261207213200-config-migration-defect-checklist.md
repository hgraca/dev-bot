---
date: 2026-12-07
keywords: ["migration", "config", "jsonc", "review", "signoz"]
---

# What a config migration has to get right (learned the expensive way)

A `1.28.0` migration (`src/_shared/migrate_signoz_mcp_url.py`) went through eight review rounds; every
finding was a class of defect, not a one-off. Check these before writing the next one.

## The write

- **Atomic replace, not `open(path, "w")`.** Truncating first means a short write or a power loss
  leaves the live config empty. Write a temp file **in the same directory** (rename must stay on one
  filesystem), copy the original's mode (`0o600` configs must stay private), re-validate the candidate,
  then `os.replace`. Leave no `.migrate-*` behind on failure.
- **Locate the root brace with the JSONC scanner**, never `text.index("{")`: a leading `// example { … }`
  comment matches first and the insert produces text that does not parse.
- **Line-wise surgery is only safe on pretty-printed files.** A member sharing its line with other
  content gets taken with it; refuse a one-line document rather than cut it. Removing the last member
  also drops a now-trailing comma — valid JSONC, but it is not byte-identical to the original.

## The values

- **`""`, `null`, `false`, `0` and whitespace all mean "unset"** to `resolve_setting`/the readers — the
  up half replaces any of them with the default; leaving one behind fails the migration's own
  post-check and strands the install without a working value.
- **Never overwrite a value the machine chose.** Up seeds only when unset; down removes only while the
  value still equals the shipped default, then drops the emptied node.
- **Register the helper in `bin/update.sh`'s capture list.** `devbot update` copies migration tooling
  aside before a downgrade switches checkouts; a helper missing from that list makes every downgrade
  past the release fail (`bin/tests/update_migration_capture_tests.bats` derives the list from the
  calls in `migrations.sh` and will catch it).

## The blast radius

A new migration needs both halves (`migration_up-X` / `migration_down-X`, parity-tested), the dist
config carrying the new default for fresh installs, and the docs describing the node — not the flat
key it replaced.
