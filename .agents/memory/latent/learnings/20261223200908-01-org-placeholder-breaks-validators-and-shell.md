---
date: 2026-12-23
keywords: ["placeholder", "fixture", "shell", "validator"]
---

# An `<ORG>` placeholder breaks anything that parses or validates it

Swapping a real organisation name for a `<ORG>` placeholder is safe in prose and docs, and
breaks in the executable spots the BATS suite exercises:

- **Validated identifiers** — the k8s catalogue rejects keys outside `^[A-Za-z0-9._-]+$`
  (`key '<ORG>' is not a valid name`), and the agent-communication PR-reference validator
  matches only `[\w.-]+/[\w.-]+`, so `<ORG>/core#4988` is read as a bare `#4988`.
- **Unquoted shell arguments** — `bash "$TOOL" <ORG>/dev-bot#172` is a stdin redirect
  (`ORG: No such file or directory`); quote it or use a valid slug.
- **TypeScript object keys** — `{ <ORG>: {...} }` does not parse; quote the key.
- **Lowercased output** — the github tools lowercase the repo slug, so a test expecting
  `<ORG>/consumer` fails where the output prints `<org>/consumer`.

Use a valid neutral placeholder (`acme`) in executable fixtures and tests; keep `<ORG>` for
prose, docs and memory. The same rule covers shipped defaults and copied assets: put a real
path behind a make variable with a valid default (`DEV_TOOLS_DIR ?= vendor/dev-tools`,
`HOSTS_DOMAIN ?= localhost`) instead of an angle-bracket literal, and keep every docs
fallback (`_config.yml`, layouts, page JS) on the same real home.
