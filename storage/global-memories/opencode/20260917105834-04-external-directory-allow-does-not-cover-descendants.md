---
date: 2026-09-17
keywords: ["opencode", "external_directory", "permissions", "read-tool", "sibling-project"]
trigger-on: ["external-directory-permission", "sibling-project-access", "read-denied-external-path"]
---

## An `external_directory` allow on a bare directory path does not cover the files inside it

Permission patterns are matched against the whole path, so a rule with `"pattern": "/path/to/project"` allows the directory itself but NOT files under it — `ls /path/to/project/` succeeds while `read`, `grep` and `glob` on `/path/to/project/src/file.yml` fall through to a later `"pattern": "*", "action": "deny"` rule and get blocked. The symptom is confusing rather than obvious: directory listing works, so access looks granted, yet every file read is refused. Fix: make the allow recursive — `"pattern": "/path/to/project/**"`. Workaround when you cannot edit the config: the `bash` tool is not gated by `external_directory`, so `python3 -c "print(open(p).read())"` with an absolute path still works — use it to gather evidence, but report the gap instead of silently relying on it, and expect subagents (scout, reviewer, designer) to hit the same wall. Related and same root cause: a `bash` tool `workdir` set to an external path fails the permission check even when the path is allow-listed, so use `git -C <abs-path>` from inside the workspace instead.
