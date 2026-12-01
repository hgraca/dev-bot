#!/usr/bin/env bash
# =============================================================================
# test-cc-inner.sh — runs INSIDE the devbot-test container, invoked by the
# test-cc.sh launcher. Provisions prereqs, fetches the Claude desktop deb,
# re-inits devbot, runs the devbot-audit prompt, then drops to an interactive
# shell so you can keep working in the same container.
# =============================================================================
set -euo pipefail
cd /app

# Never prompt mid-test (e.g. the harness default-agent question) — the run
# must not block waiting for input.
export SKIP_CONFIRM=1

# Phase output is streamed via `docker logs` to the operator's terminal — a
# non-TTY pipe — so opt into colour explicitly (a genuine pipe, e.g.
# `devbot module list | cat`, stays plain via the default no-TTY gate).
export FORCE_COLOR=1

# Use a SHARED qmd SQLite index for the devbot-test runs, living under the
# host-mounted qmd cache (~/.cache/qmd is mounted rw into every container), so
# parallel cc + oc runs index the ~600-doc global store ONCE, not once per
# container. qmd is BM25-only — no embed, no model, no llama lock (ADR
# 20260913072905-qmd-bm25-only-no-model-downloads). The host's REAL index
# (~/.cache/qmd/index.sqlite) is still never touched; this is a dedicated
# devbot-test database. Override with QMD_TEST_INDEX_PATH.
export INDEX_PATH="${QMD_TEST_INDEX_PATH:-$HOME/.cache/qmd/devbot-test/index.sqlite}"
mkdir -p "$(dirname "${INDEX_PATH}")"

# Ensure devbot + opencode are on PATH for later interactive/exec shells:
# `docker exec` shells are non-login and only read ~/.bashrc.
if ! grep -q 'devbot e2e: devbot+opencode PATH' "$HOME/.bashrc" 2>/dev/null; then
  {
    echo ""
    echo "# devbot e2e: devbot+opencode PATH (docker exec shells are non-login)"
    echo 'export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$PATH"'
  } >> "$HOME/.bashrc"
fi

# ── Duration capture ──────────────────────────────────────────────────────────
# Phase timings are collected into PHASES ("name:seconds") and printed (and
# saved to .agents/logs/test-durations.log) when the test flow reaches the
# interactive shell — so container startup cost is visible on every run.
PHASES=()
PHASE_START="$SECONDS"
_phase() { # _phase <name> — record the elapsed time of the just-finished phase
  local name="$1"
  PHASES+=("${name}:$(( SECONDS - PHASE_START ))")
  PHASE_START="$SECONDS"
}
_show_durations() {
  echo
  echo "=== Test phase durations ==="
  local total=0 entry name dur
  for entry in "${PHASES[@]}"; do
    name="${entry%%:*}"
    dur="${entry##*:}"
    printf '  %-24s %4ds\n' "${name}" "${dur}"
    total=$(( total + dur ))
  done
  printf '  %-24s %4ds\n' "TOTAL" "${total}"
  # .agents/logs is wiped by test-reinit.sh and recreated lazily only when a
  # harness session runs (cc recreates it via the audit, but not if it fails) —
  # ensure it exists first.
  mkdir -p /app/.agents/logs 2>/dev/null || true
  {
    echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] test phase durations:"
    for entry in "${PHASES[@]}"; do
      printf '  %-24s %4ds\n' "${entry%%:*}" "${entry##*:}"
    done
    printf '  %-24s %4ds\n' "TOTAL" "${total}"
  } >> /app/.agents/logs/test-durations.log 2>/dev/null || true
}

# Ensure the project config targets the claudecode harness only.
set_harness() {
  python3 - <<'PY'
import json, sys
path = "/app/.devbot.project.jsonc"
try:
    with open(path) as f:
        d = json.load(f)
except (FileNotFoundError, json.JSONDecodeError):
    d = {}
d["harness"] = "claudecode"
with open(path, "w") as f:
    json.dump(d, f, indent=2)
    f.write("\n")
PY
}
set_harness
_phase "harness config"

# Which credential the run is using, so a failed audit names its cause at once.
if [[ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]]; then
  echo "claude auth: long-lived token (CLAUDE_CODE_OAUTH_TOKEN)"
elif [[ -n "${ANTHROPIC_API_KEY:-}" ]]; then
  echo "claude auth: API key (ANTHROPIC_API_KEY)"
else
  echo "claude auth: mounted host login (~/.claude/.credentials.json)"
fi

# Seed the container-local ~/.claude.json (from the host copy mounted read-only
# at /tmp/host-claude.json) so Claude Code skips its trust + onboarding dialogs:
# trust is keyed by absolute project path, and the project here is /app.
python3 /app/seed-claude-config.py /app /tmp/host-claude.json
_phase "claude config seed"

# Prereqs (baked into the image; idempotent — sudo is NOPASSWD for this user).
sudo apt-get update >/dev/null
sudo apt-get install -y --no-install-recommends curl ca-certificates git openssh-client python3 >/dev/null
_phase "apt prereqs"

# The claude CLI is baked into the image (global npm package) — no download
# needed here.

# Make /app a real git repo for the duration of the test so git-dependent
# features work (git-report, branch-aware opencodebase-index) and git discovery
# doesn't emit "fatal: not a git repository" noise at the mount boundary.
# A stale .git from an aborted run is dropped first; the repo is removed on
# exit (see the EXIT trap at the end) so the host tree stays untouched.
if [ -e /app/.git ]; then rm -rf /app/.git; fi
git -C /app init -q
git -C /app config user.email devbot-test@example.com
git -C /app config user.name "devbot-test"
git -C /app config commit.gpgsign false
git -C /app add -A
git -C /app commit -q -m "test fixture snapshot"
echo "test git repo created in /app (removed on exit)"
_phase "git repo"

# (Re)init — handles the devbot install-if-missing + wiring. The install line
# uses the branch passed by the launcher (DEV_BOT_TEST_BRANCH, default main).
export DEV_BOT_TEST_BRANCH="${DEV_BOT_TEST_BRANCH:-main}"
. ./test-reinit.sh
_phase "reinit (install + wiring)"

# Self-contained docker: start this container's own daemon (the launcher runs
# --privileged, no host network) so dev-bot's shared MCP gateways run here and
# the audit's §4/§10 exercise real services. test-lib.sh is sourced by
# test-reinit.sh above, so start_docker_daemon is available here.
start_docker_daemon || true
_phase "docker daemon"

# Bring up dev-bot's shared MCP gateways on this container's daemon so §4 (MCP
# reachability) and §10 (docker services) have running services to audit.
# Best-effort: a startup failure must not abort the run.
# The gateway bind-mounts ${CODEBASE_MEMORY_ROOT:-$HOME} and the fixture project
# lives at /app, outside $HOME. Without this the gateway cannot see the source
# and index-project.sh silently skips it (audit-77 FAIL-1 / audit-78 FAIL-3).
export CODEBASE_MEMORY_ROOT=/app
if docker info >/dev/null 2>&1; then
  devbot up || echo "WARN: devbot up failed — docker services may be missing" >&2
fi
_phase "devbot up"

# Grant what an unattended audit needs, in claudecode's own settings:
#   - the harness state dir, so the agent can audit the harness itself;
#   - every MCP server, because a headless run cannot answer the per-call
#     consent prompt — without this each mcp__* call is denied and the audit
#     stops to ask (found by the e2e run: "Claude requested permissions ...
#     but you haven't granted it yet").
mkdir -p "${PWD}/.claude"
python3 - "${PWD}/.claude/settings.json" <<'PYEOF'
import json, os, sys

path = sys.argv[1]
data = {}
if os.path.exists(path):
    try:
        with open(path) as handle:
            data = json.load(handle) or {}
    except (json.JSONDecodeError, OSError):
        data = {}

permissions = data.setdefault("permissions", {})
allow = permissions.setdefault("allow", [])
# An allow entry must name the scope it widens (`Tool(pattern)` or a literal
# `mcp__<server>`); a bare path glob is rejected and skipped, so the state dir
# is deliberately not granted here. Edits are granted by mode instead: nothing
# can answer a per-call prompt in a headless run, and every Write/Edit was
# denied (the cc audit wrote its report through Bash).
permissions["defaultMode"] = "acceptEdits"
wanted = [
    "mcp__devbot-tools",
    "mcp__mdctx",
    "mcp__codebase-memory",
    "mcp__context7",
    "mcp__graphify",
]
for entry in wanted:
    if entry not in allow:
        allow.append(entry)

with open(path, "w") as handle:
    json.dump(data, handle, indent=2)
    handle.write("\n")
print("granted: " + ", ".join(wanted))
PYEOF
_phase "claudecode grant"

# ── Agent audit — headless (opt-in) or manual ─────────────────────────────────
# Default (no --headless on the launcher): skip the audit entirely and drop to
# an interactive shell so you can run /devbot:audit manually in the harness.
# With --headless (DEVBOT_TEST_HEADLESS=1): run /devbot:audit through claude -p.
# That is the LONG phase (5-25 min depending on model). Output streams live AND
# is tee'd to .agents/logs/devbot-audit-run.log; a heartbeat prints every 60 s
# so a long run is visibly alive. The model is chosen here rather than
# inherited, and defaults to sonnet: haiku farmed out invented findings (three
# FAILs its own logs contradicted, then a fabricated PASS), and every reported
# FAIL costs a manual verification, so the slower model is the cheaper one.
# Override with DEVBOT_TEST_CLAUDE_MODEL. `:-` and not `-`: the launcher always
# forwards this variable, so it arrives SET BUT EMPTY, and the unset-only form
# would silently default nothing.
DEVBOT_TEST_CLAUDE_MODEL="${DEVBOT_TEST_CLAUDE_MODEL:-sonnet}"
export DEVBOT_TEST_CLAUDE_MODEL

if [[ "${DEVBOT_TEST_HEADLESS:-0}" == "1" ]]; then
  echo
  echo "▶ Running headless devbot audit (/devbot:audit)..."
  echo "  (streaming below; tee'd to .agents/logs/devbot-audit-run.log)"
  echo
  mkdir -p /app/.agents/logs 2>/dev/null || true
  AUDIT_START=$(date +%s)
  ( while :; do sleep 60; echo "  ⏱ audit still running ($(( $(date +%s) - AUDIT_START ))s)…"; done ) & AUDIT_HB=$!
  set +e
  # Claude Code asks approval per MCP tool the first time it is called, and an
  # unattended run cannot answer — the audit's websearch probe was refused for
  # exactly that (audit-01 NOTE 3). Grant the one tool for THIS run through the
  # launcher's flag, never through a rule in a settings file: no project's
  # consent boundary moves, and the disputed `mcp__<server>__*` glob form is not
  # needed. `devbot` forwards every arg but `--gui`, so the flag reaches claude.
  #
  # The PROMPT comes first on purpose: `--allowedTools` is variadic, so a flag
  # placed before the prompt swallows it as another tool name and claude exits
  # with "Input must be provided ... when using --print" (caught by a container
  # round, not by anything local).
  ALLOWED_ARGS=(--allowedTools mcp__websearch__web_search_exa)
  if [[ -n "${DEVBOT_TEST_CLAUDE_MODEL:-}" ]]; then
    devbot -p --model "${DEVBOT_TEST_CLAUDE_MODEL}" "/devbot:audit" "${ALLOWED_ARGS[@]}" 2>&1 \
      | tee /app/.agents/logs/devbot-audit-run.log
  else
    devbot -p "/devbot:audit" "${ALLOWED_ARGS[@]}" 2>&1 | tee /app/.agents/logs/devbot-audit-run.log
  fi
  AUDIT_RC=${PIPESTATUS[0]}
  set -e
  kill "${AUDIT_HB}" 2>/dev/null || true
  wait "${AUDIT_HB}" 2>/dev/null || true
  _phase "agent audit"
  echo
  if [[ ${AUDIT_RC} -ne 0 ]]; then
    # A failed audit must not read as a successful launcher (review: Copilot P3).
    echo "FATAL: devbot audit run failed (exit ${AUDIT_RC}) — tail of devbot-audit-run.log:" >&2
    tail -5 /app/.agents/logs/devbot-audit-run.log 2>/dev/null | sed 's/^/  /' >&2
    exit "${AUDIT_RC}"
  else
    # Only THIS run's reserved report counts: thinking/ is shared with the
    # parallel oc audit, so "the newest report" is often the other harness's —
    # that read suppressed the retry below and the pair lost a report.
    # -s, not -f: the reserved report is pre-created EMPTY, so -f is always
    # true even when the audit wrote nothing (review B1).
    audit_report=""
    if [[ -n "${DEVBOT_AUDIT_NN:-}" && -s "/app/.agents/memory/thinking/devbot-audit-${DEVBOT_AUDIT_NN}.md" ]]; then
      audit_report="/app/.agents/memory/thinking/devbot-audit-${DEVBOT_AUDIT_NN}.md"
    fi
    if [[ -n "${audit_report}" ]]; then
      echo "✔ audit report written: ${audit_report}"
    else
      # A run that ends [PARTIAL] stops with its checks done and no report, and
      # the pair cannot land without one. One bounded re-prompt asks for the
      # report only; a second miss is a real failure the gate must see.
      echo "↻ audit ended without a report — asking for it once more"
      retry_report="/app/.agents/memory/thinking/devbot-audit-${DEVBOT_AUDIT_NN:-next}.md"
      claude -p --model "${DEVBOT_TEST_CLAUDE_MODEL}" \
        "You ran the /devbot:audit checklist and stopped before writing the report. Write it now to ${retry_report}, covering the sections you verified and naming the FAIL rows you found with their evidence. Do not re-run any checks; write the report, then stop." \
        2>&1 | tee -a /app/.agents/logs/devbot-audit-run.log
      audit_report=""
      if [[ -n "${DEVBOT_AUDIT_NN:-}" && -s "/app/.agents/memory/thinking/devbot-audit-${DEVBOT_AUDIT_NN}.md" ]]; then
        audit_report="/app/.agents/memory/thinking/devbot-audit-${DEVBOT_AUDIT_NN}.md"
      fi
      if [[ -n "${audit_report}" ]]; then
        echo "✔ audit report written on the retry: ${audit_report}"
      else
        echo "WARN: audit exited 0 and wrote NO devbot-audit-*.md report — see devbot-audit-run.log"
      fi
    fi
  fi
else
  echo "(headless audit skipped — run /devbot:audit manually in the harness below)"
fi

# Remove the test git repo when the container exits so the host mount
# (/app = this run's isolated copy) stays a plain directory. NOTE: not `exec` —
# the EXIT trap must fire after the interactive shell ends.
cleanup_test_repo() {
  if [ -e /app/.git ]; then
    rm -rf /app/.git
    echo "(removed test git repo from /app)"
  fi

  # Stage the claudecode harness logs into /app so the host launcher can sync
  # them back after the container is removed (--rm). Claude Code's per-server
  # MCP logs live under ~/.cache/claude-cli-nodejs/ INSIDE the container — not
  # on any host mount — so without this copy they vanish at container exit.
  # The launcher's sync_run_outputs() collects them under
  # .agents/logs/<report-id>/harness/ on the host.
  local claude_log_dir="$HOME/.cache/claude-cli-nodejs"
  if [ -d "${claude_log_dir}" ]; then
    mkdir -p /app/.agents/logs/harness
    cp -R "${claude_log_dir}/." /app/.agents/logs/harness/ 2>/dev/null || true
    echo "(staged claude harness logs to /app/.agents/logs/harness)"
  fi
}
trap cleanup_test_repo EXIT

_show_durations

# ── Signal the host launcher that the phases are complete ────────────────────
# The launcher runs this container DETACHED (docker run -d) and attaches the
# interactive shell afterwards via `docker exec -it` (docker run -it stdin is
# unreliable across terminals). Touch a readiness file on the host-mounted
# /app so the launcher knows the phases finished, then either exit
# (non-interactive) or stay alive until the launcher execs a shell and the
# user leaves.
mkdir -p /app/.agents 2>/dev/null || true
touch /app/.agents/.test-ready

if [[ "${DEVBOT_TEST_NONINTERACTIVE:-0}" == "1" ]]; then
  echo "=== Test complete (non-interactive) — exiting ==="
  exit 0
fi

echo "=== Phases complete — the host launcher will attach an interactive shell (docker exec -it). ==="
while :; do sleep 3600; done
