---
name: devbot:audit-fix
description: Grab an audit report (produced by devbot:audit slash command) and address the flagged issues.
---

The slash command devbot:audit has been run, inspect the latest audit report and address any issues found.

You can find the report under `tests/test-project/<devbot_dir>/memory/thinking/devbot-audit-NN.md`,
where `NN` is the next sequential integer starting at `01`.
List the existing `devbot-audit-*.md` files in that directory to find the last one — and when the
caller names a report (the loop hands over the pair), read that file instead of guessing.

If no report can be found under `tests/test-project/<devbot_dir>/memory/thinking/devbot-audit-NN.md`, then
try within the project root path itself `<devbot_dir>/memory/thinking/devbot-audit-NN.md`.

The label `<devbot_dir>` is the config `devbot_dir`, set in `.devbot.project.jsonc:devbot_dir`
or `.devbot.global.jsonc:devbot_dir`, which is `.agents` by default.

## When the pair never landed

`make audit` exits `2` when a launcher failed or a report is missing, and that is a stop, not a
retry: one report cannot tell "clean" from "not audited". There is exactly one exception, and it is
about the **launch**:

A launcher failing because runtime state in the audited tree cannot resolve inside the container —
a `.kube` or `.certs` symlink `worktree.sh create` pointed at an absolute host path, or an `.env`
link in a worktree created before `create` copied that file instead — which `test-reinit.sh`'s
`cp -a` preserves and the mount does not carry. The log says
`cp: not writing through dangling symlink '…/.env'` and the install aborts before either audit
starts.

Then, and only then: diagnose it, materialise the link on the host, and re-run the audit **once**.
The link is whichever one the log names — `.env` in the common case, but `.kube` and `.certs` fail
identically:

```
cd <worktree> && rm -f <link> && cp -a <main-checkout>/<link> <link>
```

`-f` on the removal and `-a` on the copy because the target may be a directory
(`.kube`, `.certs`): `rm` without `-f` prompts inside a non-interactive shell, and
`cp` without `-a` refuses a directory outright. `rm -f` also refuses a real
directory, so a worktree whose `.kube` is not a link is left alone rather than
emptied.

A second failure, or a failure whose cause you cannot name, keeps the stop rule — report it.

The exception covers the launch, never the reports: a pair still has to land with no `FAIL` row
before any fix starts.
