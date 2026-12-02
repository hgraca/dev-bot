---
date: 2026-12-02
keywords: ["dynamic-mcp", "mcp.dynamic.json", "runtime-manifest", "server-name"]
---

# A dynamic module publishes the SERVER name as its runtime group

`_devbot_publish_runtime_mcp <project> <group> <defs>` writes `<group>.json` into
`.agents/mcp-runtime/`, and `_devbot_apply_runtime_mcps` translates each group file into one
harness manifest named `<group>.mcp.json`. The `group` therefore decides two things people
usually think are the server's: the filename and the prune key.

`netsuite` gets this right by naming the group after the server (`netsuite-<account>`), so the
emitted file, the `.owned.<harness>` record and the prune keep-set all agree. A module that
publishes its _module_ name as the group while naming the server something else
(`group=amplitude`, server `amplitude-eu`) produces `.opencode/amplitude.mcp.json` whose filename
disagrees with the server key inside — confusing, and easy to write a test against that then
encodes the wrong filename.

Publishing the server name as the group (`_devbot_publish_runtime_mcp "$PROJECT_DIR" "$server"`)
keeps `_devbot_prune_runtime_mcp "$PROJECT_DIR" "$PREFIX" "$server"` meaningful: the prefix still
sweeps a family (`amplitude-eu`, `amplitude-us`), and the keep-set names the one that stays.
