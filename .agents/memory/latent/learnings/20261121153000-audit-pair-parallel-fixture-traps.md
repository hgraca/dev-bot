---
date: 2026-11-21
keywords: ["audit", "fixture", "parallel", "cc", "oc", "claudecode", "opencode"]
---

# The parallel cc/oc audit fixture has four traps that each look like a clean run

Running both harness audits against one tree (`tests/test-project/full-audit.sh`) surfaced four
distinct ways a run reports success while one harness audited nothing:

- **`thinking/` is bind-mounted and shared.** The cc inner's "did I write a report?" check found the
  _other_ run's report and skipped its retry. Key the check on the run's own reserved
  `devbot-audit-<NN>.md`.
- **The reserved report is pre-created EMPTY** (`reserve_audit_nn`), so `-f` is always true. Use `-s`,
  and validate the shape (a heading, more than a handful of lines) — the retry prompt can write
  anything non-empty.
- **`docker run -d --rm`** deletes the container before `docker inspect` can read its exit code, so a
  harness that died mid-audit exits the launcher 0. Drop `--rm` (cleanup already removes it) and read
  `{{.State.ExitCode}}` on every non-interactive path.
- **`DEV_BOT_TEST_LOCAL_SRC`** installs into its own copy, so a hardcoded
  `$HOME/.local/share/dev-bot` path breaks the grant step. Use `DEV_BOT_INSTALL_DIR`, which
  `test-reinit.sh` already exports.

A gate that counts new report _files_ is not a gate: attribute one report per launcher from that
launcher's own log line, and treat a probe file (`devbot-audit-probe-<NN>-*`) as not a report.
