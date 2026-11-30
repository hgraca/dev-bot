# shellcheck shell=bash
# Runs as the host uid (Pattern A image) — put ~/.local/bin on PATH first so
# the devbot link is found. npm's global prefix also points at ~/.local so
# `npm install -g` (used by the qmd installer) works as this non-root user.
export PATH="$HOME/.local/bin:$PATH"
npm config set prefix "$HOME/.local" 2>/dev/null || true

# If devbot is not installed, install it with the documented install line
# (docs homepage hero). The branch to install comes from the launcher
# (DEV_BOT_TEST_BRANCH, default main) — e.g. `./test-oc.sh my-branch`.
BRANCH="${DEV_BOT_TEST_BRANCH:-main}"
LOCAL_SRC="${DEV_BOT_TEST_LOCAL_SRC:-}"
if ! command -v devbot >/dev/null 2>&1; then
  if [[ -n "${LOCAL_SRC}" && -f "${LOCAL_SRC}/bin/install.sh" ]]; then
    # Install from a local checkout or worktree, so an unmerged branch can be
    # audited without pushing it anywhere. The mount is read-only and the
    # installer writes into its own root (vendor, storage, node_modules), so it
    # works on a copy — which also leaves the host tree untouched.
    LOCAL_COPY="$HOME/devbot-src"
    echo "devbot not found — installing from the local checkout at ${LOCAL_SRC}..."
    [[ -d "${LOCAL_COPY}" ]] && rm -r "${LOCAL_COPY}"
    cp -a "${LOCAL_SRC}" "${LOCAL_COPY}"
    ( cd "${LOCAL_COPY}" && bash ./install.sh )
    DEV_BOT_INSTALL_DIR="${LOCAL_COPY}"
    export DEV_BOT_INSTALL_DIR
  else
    echo "devbot not found — installing (branch: ${BRANCH})..."
    curl -fsSL "https://raw.githubusercontent.com/hgraca/dev-bot/${BRANCH}/install.sh" | bash -s -- --org hgraca --branch "${BRANCH}"
  fi
fi

# The self-contained fixture runs no host ollama (no --network host). The gate
# warns (never aborts) when the installed dev-bot selects opencodebase-index; the
# shipped default (codebase-memory + mdctx) needs no ollama. See
# require_host_ollama_for_codebase_engine in test-lib.sh.
# shellcheck source=./test-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/test-lib.sh"
require_host_ollama_for_codebase_engine "${DEV_BOT_INSTALL_DIR:-$HOME/.local/share/dev-bot}"

echo
echo "removing old files..."
rm \
  -rf \
  .agents/agents \
  .agents/commands \
  .agents/skills \
  .agents/tools \
  .agents/logs \
  graphify-out \
  .graphifyignore \
  .playwright-mcp \
  AGENTS.md \
  .opencode \
  .codex \
  .cursor \
  .claude \
  .mcp.json \
  AGENTS.md \
  CLAUDE.md \
  opencode.jsonc \
  repomix.config.json
#   \
#  ~/.agents
#  graphify-out \
#  .devbot.project.jsonc \

echo
echo "running 'devbot reinit'..."
echo
devbot reinit
echo

# ── Byte-idempotency probe (audit-32 NOTE, fixed in audit-33) ────────────────
# `devbot reinit` must be byte-idempotent: re-running it on an already-
# initialized project must not change any generated file. Known drift causes
# (all fixed): remove_mcp_key.py's whole-file json.dump rewrite (expanded
# layout + dropped comments), the graphify AGENTS.md section-removal leaving a
# trailing blank, and reset.sh churning MCP keys that already match their
# module templates (reordering the mcp map). Snapshot after reinit #1, reinit
# a second time, and byte-compare the generated files.
BYTE_IDEM_FILES=(
  ".devbot.project.jsonc"
  "AGENTS.md"
  "CLAUDE.md"
  "opencode.jsonc"
  ".mcp.json"
)
echo
echo "running second 'devbot reinit' (byte-idempotency probe)..."
echo
BYTE_IDEM_SNAP="$(mktemp -d)"
for f in "${BYTE_IDEM_FILES[@]}"; do
  if [[ -f "$f" ]]; then
    mkdir -p "$(dirname "${BYTE_IDEM_SNAP}/${f}")"
    cp "$f" "${BYTE_IDEM_SNAP}/${f}"
  fi
done
devbot reinit
# Record the captured evidence for the in-session audit (§1): per-file SHA-256
# byte values + the verdict. This runs BEFORE the harness starts, so start.sh
# rotates the log into .agents/logs/rotated/ and the audit reports PASS/FAIL
# from captured evidence instead of NOT-RUN. A FAIL never aborts provisioning.
BYTE_IDEM_LOG=".agents/logs/byte-idempotency.log"
mkdir -p "$(dirname "${BYTE_IDEM_LOG}")"
BYTE_IDEM_FAIL=0
byte_idempotency_report "${BYTE_IDEM_SNAP}" "." "${BYTE_IDEM_LOG}" \
  "${BYTE_IDEM_FILES[@]}" || BYTE_IDEM_FAIL=$?
rm -r "${BYTE_IDEM_SNAP}" 2>/dev/null || true
if (( BYTE_IDEM_FAIL != 0 )); then
  echo "  (byte-idempotency evidence: ${BYTE_IDEM_LOG})" >&2
fi
echo

# Grant the dev-bot install dir through opencode's external_directory
# permission: the agent must read/write the install (skills, agents, hooks,
# tools) while auditing. Merges into the existing map (idempotent, JSONC
# preserved). Only meaningful when opencode.jsonc exists; skip in a
# claudecode-only flow rather than letting the script print its misleading
# "skip: ... not found" line.
_DEV_BOT_INSTALL="${DEV_BOT_INSTALL_DIR:-$HOME/.local/share/dev-bot}"
if [[ -f "${PWD}/opencode.jsonc" ]]; then
  python3 "${_DEV_BOT_INSTALL}/src/_shared/upsert_opencode_permission.py" \
    "${PWD}/opencode.jsonc" "${_DEV_BOT_INSTALL}/**"
fi

# The memory self-heal prune lives in the harness `start.sh`, which the headless
# launch path (`opencode run …` / `claude -p …`) bypasses — so §5 could never
# observe it and recorded NOT-RUN on every opencode round (audit-04 §5). Launch
# it here, the way start.sh does, so its synchronous marker is in
# memory-index.log before the harness starts and the audit reads evidence
# instead of writing NOT-RUN. The subshell keeps the library's variables out of
# this script; the prune itself is detached inside the tool and outlives it.
if [[ -f "${_DEV_BOT_INSTALL}/src/_shared/functions.sh" ]]; then
  (
    # shellcheck source=/dev/null
    source "${_DEV_BOT_INSTALL}/src/_shared/functions.sh"
    _devbot_prune_memories_detached "${PWD}" "audit fixture (headless launch)"
  ) || true
  # The helper returns 0 on every skip path (module disabled, no vault, engine
  # missing), so the marker is what proves it fired — assert the evidence, not
  # the exit code, or §5 cannot tell "skipped" from "fired".
  grep -q "reindex-memories-prune-start" "${PWD}/.agents/logs/memory-index.log" 2>/dev/null \
    || echo "WARN: memory prune did not fire — §5 will record NOT-RUN" >&2
fi

# Pre-seed the opencode-codebase-index plugin cache to a COMPLETE state
# (including native/*.node) before opencode ever loads it. opencode's runtime
# fetch extracts the package progressively, and the plugin resolves its native
# binding once at load — loading mid-extraction silently degrades it to the
# mock binding (no parsing / indexing) for the whole session. opencode reuses
# a complete cache, so this is a no-op when the Dockerfile bake already seeded
# it. Belt-and-braces for containers whose image predates the bake.
CBI_CACHE="$HOME/.cache/opencode/packages/opencode-codebase-index@latest"
if [ ! -d "$CBI_CACHE/node_modules/opencode-codebase-index/native" ]; then
  mkdir -p "$CBI_CACHE"
  npm install --no-save --no-audit --no-fund --prefix "$CBI_CACHE" opencode-codebase-index@0.25.1 >/dev/null
fi

# qmd is BM25-only — no model download, no embeddings (ADR
# 20260913072905-qmd-bm25-only-no-model-downloads). Nothing to pull or warm.
