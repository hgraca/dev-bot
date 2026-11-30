---
date: 2026-11-27
keywords: ["kafka", "mcp", "credentials", "module"]
see: ["global/mcp/20261127090100-mcp-confluent-launch-and-config-contract.md"]
---

## The `kafka` module resolves credentials into a private config, not the environment

The module wires `@confluentinc/mcp-confluent` one server per configured connection (`kafka-<name>`), and its credential transport is the decision to preserve: **every `${VAR}` the rendered config references is resolved by the launcher and written into the config**, which is 0600 in a 0700 directory and content-addressed (`storage/kafka/<connection>-<sha256:16>.yaml`). The server is then exec'd under a scrubbed environment (`env -i` with `PATH`, `HOME`, `TMPDIR`, `LANG`, `DO_NOT_TRACK` only).

Three alternatives were tried and each leaked somewhere: exporting the connection's values (`env -i VAR=secret …`) puts them in `env`'s argv, readable through `ps`; sourcing the repo `.env` hands a third-party npm process every credential in it; and leaving `${VAR}` for the server to interpolate needs the values in its environment either way. Resolving into one private file is the only arrangement where the secret appears in exactly one place. A catalogue therefore names its credential **once** (`auth: {key: "${DEV_KAFKA_USER}"}`), and the launcher reads it from the shell or `.env`; the intermediate `env` block was removed because it was a rename-only layer.

Two gates make the surface read-only: `--allow-tools` (the write tools never register) and `read_only: true` in the rendered config (a mutating tool an upgrade adds cannot run either). `devbot update` proves every allowlisted name still exists in the new version before moving the pin, because `--allow-tools` ignores an unknown name with a warning. A `--check` mode renders the config and, when the binary is installed, runs it with stdin closed — the server parses its config and exits, so a schema change is caught at `devbot reinit` rather than at an agent's first call. `--print-config` deliberately shows references unresolved (and masks literal credentials) so inspecting a connection cannot spill a secret into a terminal or a log.
