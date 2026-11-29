#!/usr/bin/env bats
# =============================================================================
# src/agentic/graphify/tests/graphify_tests.bats
# Tests for the graphify bash entrypoint.
# Tests from the bash entrypoint, covering all options and outputs.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  TOOL="$MODULE_DIR/tools/graphify.sh"
  FIXTURES="$TEST_DIR/fixtures"

  # Stub the graphify CLI so all tests are hermetic. The real CLI
  # builds/rebuilds the knowledge graph (AST extraction + LLM steps), which
  # takes minutes and hangs `make test` — never appropriate in a suite.
  # The stub records its args so tests assert correct delegation.
  FAKE_BIN="$(mktemp -d)"
  cat > "${FAKE_BIN}/graphify" <<'EOF'
#!/usr/bin/env bash
printf 'graphify-args: %s\n' "$*"
EOF
  chmod +x "${FAKE_BIN}/graphify"
  PATH="${FAKE_BIN}:${PATH}"
  export PATH
}

teardown() {
  rm -rf "${FAKE_BIN}"
  [[ -n "${SKILL_ROOT:-}" ]] && rm -rf "${SKILL_ROOT}" || true
  [[ -n "${GATE_ROOT:-}" ]] && rm -rf "${GATE_ROOT}" || true
  if [[ -n "${SCOPE_PROJECT:-}" ]]; then
    chmod -R u+w "${SCOPE_PROJECT}" 2>/dev/null || true
    rm -rf "${SCOPE_PROJECT}" || true
  fi
  return 0
}

# ── init.sh: .opencode/opencode.json legacy-plugin cleanup (audit-37 §4) ──────
# Every reinit rewrote .opencode/opencode.json via an unconditional
# `jq … > tmp && mv tmp file` even when the graphify plugin entry was already
# absent — byte-identical content, churned mtime on a legacy stub that nothing
# else owns. init.sh must skip the mv when the jq output equals the input.

setup_opencode_project() {
  local dir="$1"
  mkdir -p "${dir}/.opencode" "${dir}/.agents/memory/active" "${dir}/graphify-out"
  printf '{\n  "harness": "opencode"\n}\n' \
    > "${dir}/.devbot.project.jsonc"
  printf '{"plugin":[".opencode/plugins/graphify.js"]}\n' \
    > "${dir}/.opencode/opencode.json"
  # Pre-built graph so init.sh skips the background `graphify update .` build.
  printf '{"directed":true,"nodes":[],"links":[]}\n' \
    > "${dir}/graphify-out/graph.json"
}

@test "init.sh: removes the legacy graphify plugin entry from .opencode/opencode.json" {
  command -v jq >/dev/null 2>&1 || skip "jq not installed"
  local proj
  proj="$(mktemp -d)"
  setup_opencode_project "${proj}"

  run bash "${MODULE_DIR}/init.sh" "${proj}"

  assert_success
  run jq -r '.plugin[]?' "${proj}/.opencode/opencode.json"
  refute_output --partial "graphify"

  rm -rf "${proj}"
}

@test "init.sh: does not rewrite .opencode/opencode.json when already clean (no mtime churn)" {
  command -v jq >/dev/null 2>&1 || skip "jq not installed"
  local proj sentinel
  proj="$(mktemp -d)"
  setup_opencode_project "${proj}"

  # First run cleans the plugin entry (real change, mv expected).
  run bash "${MODULE_DIR}/init.sh" "${proj}"
  assert_success

  # Second run: content must stay byte-identical AND the file must not be
  # touched. A sentinel created before the run must remain newer than the file
  # if the mv is (correctly) skipped.
  cp "${proj}/.opencode/opencode.json" "${proj}/before.json"
  sentinel="$(mktemp)"

  run bash "${MODULE_DIR}/init.sh" "${proj}"
  assert_success

  cmp -s "${proj}/before.json" "${proj}/.opencode/opencode.json"
  assert_success
  run find "${proj}/.opencode/opencode.json" -newer "${sentinel}" -print
  refute_output --partial "opencode.json"

  rm -rf "${proj}" "${sentinel}"
}

# ── Help flag ─────────────────────────────────────────────────────────────────

@test "--help: prints usage and exits 0" {
  run bash "$TOOL" --help

  assert_success
  assert_output --partial "Usage:"
  assert_output --partial "query"
  assert_output --partial "path"
  assert_output --partial "explain"
  assert_output --partial "update"
}

@test "--help: -h also prints usage" {
  run bash "$TOOL" -h

  assert_success
  assert_output --partial "Usage:"
}

# ── No arguments ──────────────────────────────────────────────────────────────

@test "no args: prints help and exits 0" {
  run bash "$TOOL"

  assert_success
  assert_output --partial "Usage:"
}

# ── Unknown command ───────────────────────────────────────────────────────────

@test "unknown command: prints error and exits 1" {
  run bash "$TOOL" nonexistent

  assert_failure
  assert_output --partial "FATAL:"
  assert_output --partial "nonexistent"
}

# ── graph-stats ───────────────────────────────────────────────────────────────

@test "graph-stats: no graph found exits 0 with message" {
  # Run from a temp dir with no graphify-out
  local tmpdir
  tmpdir="$(mktemp -d)"

  run bash -c "cd '$tmpdir' && bash '$TOOL' graph-stats"

  assert_success
  assert_output --partial "No graph found"

  rm -rf "$tmpdir"
}

@test "graph-stats: prints table when graph exists" {
  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/graphify-out"
  cp "$FIXTURES/sample-graph.json" "$tmpdir/graphify-out/graph.json"

  run bash -c "cd '$tmpdir' && bash '$TOOL' graph-stats"

  assert_success
  assert_output --partial "Graph Statistics"
  assert_output --partial "Nodes"
  assert_output --partial "Edges"
  assert_output --regexp '5[[:space:]]*\|'

  rm -rf "$tmpdir"
}

# ── god-nodes ─────────────────────────────────────────────────────────────────

@test "god-nodes: prints table of most connected nodes when graph exists" {
  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/graphify-out"
  cp "$FIXTURES/sample-graph.json" "$tmpdir/graphify-out/graph.json"

  run bash -c "cd '$tmpdir' && bash '$TOOL' god-nodes"

  assert_success
  assert_output --partial "Most Connected Nodes"
  assert_output --partial "Connections"

  rm -rf "$tmpdir"
}

# ── query (requires graphify CLI) ─────────────────────────────────────────────

@test "query: requires a question" {
  run bash "$TOOL" query

  assert_failure
  assert_output --partial "FATAL:"
  assert_output --partial "query"
}

@test "query: delegates to graphify CLI" {
  run bash "$TOOL" query "test question"

  assert_success
  assert_output --partial "graphify-args: query test question"
}

@test "query --dfs: passes --dfs flag to traversal" {
  run bash "$TOOL" query "test question" --dfs

  assert_success
  assert_output --partial "graphify-args: query test question --dfs"
}

# ── path (requires graphify CLI) ──────────────────────────────────────────────

@test "path: requires two arguments" {
  run bash "$TOOL" path

  assert_failure
  assert_output --partial "FATAL:"
  assert_output --partial "path"
}

@test "path: requires both source and target" {
  run bash "$TOOL" path "SourceOnly"

  assert_failure
  assert_output --partial "FATAL:"
  assert_output --partial "path"
}

@test "path: delegates to graphify CLI" {
  run bash "$TOOL" path "UserController" "Database"

  # Exact match: a partial match would also pass the old arg-duplication bug
  # (path A B A B), which this test must catch.
  assert_success
  assert_output "graphify-args: path UserController Database"
}

# ── explain (requires graphify CLI) ───────────────────────────────────────────

@test "explain: requires a node name" {
  run bash "$TOOL" explain

  assert_failure
  assert_output --partial "FATAL:"
  assert_output --partial "explain"
}

@test "explain: delegates to graphify CLI" {
  run bash "$TOOL" explain "UserController"

  assert_success
  assert_output --partial "graphify-args: explain UserController"
}

# ── update ─────────────────────────────────────────────────────────────────────

@test "update: delegates to graphify CLI" {
  run bash "$TOOL" update

  # Header printed before delegating; the stub records the rebuild command.
  assert_success
  assert_output --partial "Updating Knowledge Graph"
  assert_output --partial "graphify-args: update ."
}

# ── Edge cases ─────────────────────────────────────────────────────────────────

@test "empty graph file: handles gracefully" {
  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/graphify-out"
  echo '{"nodes":[],"links":[]}' > "$tmpdir/graphify-out/graph.json"

  run bash -c "cd '$tmpdir' && bash '$TOOL' graph-stats"

  assert_success
  assert_output --partial "Nodes"
  assert_output --regexp '0[[:space:]]*\|'

  rm -rf "$tmpdir"
}

@test "pipe mode: reads query from stdin" {
  run bash -c 'printf "how does auth work" | bash '"$TOOL"' query'

  assert_success
  assert_output --partial "graphify-args: query how does auth work"
}

@test "god-nodes: empty graph shows zero connections" {
  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/graphify-out"
  echo '{"nodes":[],"links":[]}' > "$tmpdir/graphify-out/graph.json"

  run bash -c "cd '$tmpdir' && bash '$TOOL' god-nodes"

  assert_success
  assert_output --partial "Most Connected Nodes"

  rm -rf "$tmpdir"
}

# ── init.sh tests ──────────────────────────────────────────────────────────────

setup_init() {
  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  INIT_TOOL="$MODULE_DIR/init.sh"
}

@test "init.sh: reports error when graphify not installed (text check)" {
  setup_init

  # The init.sh checks `command -v graphify` and errors before doing anything.
  # We can verify the error text exists in the script source.
  run grep -q "graphify not found" "$INIT_TOOL"
  assert_success
}

@test "init.sh: creates .graphifyignore with src scope" {
  if ! command -v graphify &>/dev/null; then
    skip "graphify CLI not installed"
  fi

  setup_init

  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/src"
  mkdir -p "$tmpdir/.git/hooks"
  printf '# test\n' > "$tmpdir/.gitignore"

  STORAGE_ROOT="$tmpdir/graphify-storage" run bash "$INIT_TOOL" "$tmpdir"

  assert_success
  assert_output --partial "Restricting graphify index to src/"
  assert_output --partial "Created .graphifyignore"
  # Verify the file was actually created and the scope is enforced with the
  # BARE negation form (the leading-slash form matches nothing on 0.8.35).
  [[ -f "$tmpdir/.graphifyignore" ]]
  run grep -Fx '/*' "$tmpdir/.graphifyignore"
  assert_success
  run grep -Fx '!src' "$tmpdir/.graphifyignore"
  assert_success
  run grep -Fx '!/src' "$tmpdir/.graphifyignore"
  assert_failure

  rm -rf "$tmpdir"
}

@test "init.sh: creates .graphifyignore with app scope" {
  if ! command -v graphify &>/dev/null; then
    skip "graphify CLI not installed"
  fi

  setup_init

  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/app"
  mkdir -p "$tmpdir/.git/hooks"
  printf '# test\n' > "$tmpdir/.gitignore"

  STORAGE_ROOT="$tmpdir/graphify-storage" run bash "$INIT_TOOL" "$tmpdir"

  assert_success
  assert_output --partial "Restricting graphify index to app/"
  assert_output --partial "Created .graphifyignore"
  # Verify the file was actually created and the scope is enforced with the
  # BARE negation form (the leading-slash form matches nothing on 0.8.35).
  [[ -f "$tmpdir/.graphifyignore" ]]
  run grep -Fx '/*' "$tmpdir/.graphifyignore"
  assert_success
  run grep -Fx '!app' "$tmpdir/.graphifyignore"
  assert_success
  run grep -Fx '!/app' "$tmpdir/.graphifyignore"
  assert_failure

  rm -rf "$tmpdir"
}

@test "init.sh: writes graphify-out/ to .gitignore and .git/info/exclude" {
  if ! command -v graphify &>/dev/null; then
    skip "graphify CLI not installed"
  fi

  setup_init

  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/src"
  mkdir -p "$tmpdir/.git/hooks"

  STORAGE_ROOT="$tmpdir/graphify-storage" run bash "$INIT_TOOL" "$tmpdir"

  assert_success
  # .gitignore is required by the opencodebase-index watcher; .git/info/exclude is not read by it.
  run grep -q '^graphify-out/$' "$tmpdir/.gitignore"
  assert_success
  run grep -q '^graphify-out/$' "$tmpdir/.git/info/exclude"
  assert_success

  rm -rf "$tmpdir"
}

@test "init.sh: copies graphify bootstrap memory from module template" {
  if ! command -v graphify &>/dev/null; then
    skip "graphify CLI not installed"
  fi

  setup_init

  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/src"
  mkdir -p "$tmpdir/.git/hooks"

  STORAGE_ROOT="$tmpdir/graphify-storage" run bash "$INIT_TOOL" "$tmpdir"

  assert_success
  assert_output --partial "Installed graphify bootstrap memory"
  [[ -f "$tmpdir/.agents/memory/active/modules/graphify.md" ]]
  run grep -q '^## graphify' "$tmpdir/.agents/memory/active/modules/graphify.md"
  assert_success

  rm -rf "$tmpdir"
}

@test "init.sh: writes module memory before the graphify CLI gate" {
  # reinit clears active/modules/, so a copy below the `command -v graphify`
  # exit would drop the module's always-on context whenever the CLI is absent.
  setup_init

  local mem gate
  mem="$(grep -n '_devbot_write_module_memory' "$INIT_TOOL" | head -1 | cut -d: -f1)"
  gate="$(grep -n 'command -v graphify >/dev/null' "$INIT_TOOL" | head -1 | cut -d: -f1)"

  assert [ -n "$mem" ]
  assert [ -n "$gate" ]
  assert [ "$mem" -lt "$gate" ]
}

@test "init.sh: does not write through a symlinked bootstrap memory file" {
  if ! command -v graphify &>/dev/null; then
    skip "graphify CLI not installed"
  fi

  setup_init

  local tmpdir outside
  tmpdir="$(mktemp -d)"
  outside="$(mktemp -d)"
  mkdir -p "$tmpdir/src" "$tmpdir/.git/hooks"
  mkdir -p "$tmpdir/.agents/memory/active/modules"
  printf 'untouched\n' > "$outside/victim.md"
  ln -s "$outside/victim.md" "$tmpdir/.agents/memory/active/modules/graphify.md"

  STORAGE_ROOT="$tmpdir/graphify-storage" run bash "$INIT_TOOL" "$tmpdir"

  assert_success
  run cat "$outside/victim.md"
  assert_output "untouched"
  run grep -q '^## graphify' "$tmpdir/.agents/memory/active/modules/graphify.md"
  assert_success

  rm -r "$outside"
  rm -rf "$tmpdir"
}

@test "init.sh: removes the pre-modules graphify memory file" {
  if ! command -v graphify &>/dev/null; then
    skip "graphify CLI not installed"
  fi

  setup_init

  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/src"
  mkdir -p "$tmpdir/.git/hooks"
  mkdir -p "$tmpdir/.agents/memory/active"
  printf '## graphify\n\nstale\n' > "$tmpdir/.agents/memory/active/graphify.md"

  STORAGE_ROOT="$tmpdir/graphify-storage" run bash "$INIT_TOOL" "$tmpdir"

  assert_success
  assert [ -f "$tmpdir/.agents/memory/active/modules/graphify.md" ]
  assert [ ! -e "$tmpdir/.agents/memory/active/graphify.md" ]

  rm -rf "$tmpdir"
}

@test "init.sh: removes graphify section from AGENTS.md if present" {
  if ! command -v graphify &>/dev/null; then
    skip "graphify CLI not installed"
  fi

  setup_init

  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/src"
  mkdir -p "$tmpdir/.git/hooks"
  printf '## graphify\nSome graphify content.\n\n## Other\nkeep me\n' > "$tmpdir/AGENTS.md"

  STORAGE_ROOT="$tmpdir/graphify-storage" run bash "$INIT_TOOL" "$tmpdir"

  assert_success
  assert_output --partial "Removed graphify section from AGENTS.md"
  run grep -q '## graphify' "$tmpdir/AGENTS.md"
  assert_failure
  run grep -q 'keep me' "$tmpdir/AGENTS.md"
  assert_success

  rm -rf "$tmpdir"
}

@test "init.sh: skips graph build when already exists" {
  if ! command -v graphify &>/dev/null; then
    skip "graphify CLI not installed"
  fi

  setup_init

  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/graphify-out"
  mkdir -p "$tmpdir/.git/hooks"
  echo '{"nodes":[],"links":[]}' > "$tmpdir/graphify-out/graph.json"

  STORAGE_ROOT="$tmpdir/graphify-storage" run bash "$INIT_TOOL" "$tmpdir"

  assert_output --partial "already built"

  rm -rf "$tmpdir"
}

@test "init.sh: removes the CLI's unnamespaced .claude/skills/graphify copy after claude install" {
  # audit-31 §3: `graphify install --platform claude --project` writes an
  # unnamespaced .claude/skills/graphify/SKILL.md (name: graphify). The
  # claudecode harness flattens dev-bot's own namespaced skill as
  # .claude/skills/devbot:graphify — if the CLI's stale copy survives, both
  # coexist and every reinit re-migrates the old one as a "user skill",
  # producing .bkp churn. init.sh must remove the CLI's copy, mirroring the
  # opencode branch's cleanup of .opencode/skills/graphify.
  setup_init

  # The shared setup() stub only echoes args — replace it with a behavioral
  # stub that mimics the real CLI: `install --platform claude --project`
  # writes the unnamespaced skill dir into the project.
  cat > "${FAKE_BIN}/graphify" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "install" && "$2" == "--platform" && "$3" == "claude" && "$4" == "--project" ]]; then
  mkdir -p .claude/skills/graphify/references
  printf '%s\n' "---" "name: graphify" "---" "" "# Graphify" \
    > .claude/skills/graphify/SKILL.md
  echo "skill installed -> .claude/skills/graphify/SKILL.md"
  exit 0
fi
if [[ "$1" == "install" && "$2" == "--platform" && "$3" == "opencode" && "$4" == "--project" ]]; then
  mkdir -p .opencode/skills/graphify
  printf '%s\n' "---" "name: graphify" "---" "" "# Graphify" \
    > .opencode/skills/graphify/SKILL.md
  echo "skill installed -> .opencode/skills/graphify/SKILL.md"
  exit 0
fi
printf 'graphify-args: %s\n' "$*"
EOF
  chmod +x "${FAKE_BIN}/graphify"

  local tmpdir
  tmpdir="$(mktemp -d)"
  mkdir -p "$tmpdir/src"
  mkdir -p "$tmpdir/.git/hooks"
  printf '# test\n' > "$tmpdir/.gitignore"
  # The claudecode branch only runs when claudecode is the selected harness,
  # and the project config overrides the global one.
  cat > "$tmpdir/.devbot.project.jsonc" <<'JSON'
{
  "harness": "claudecode"
}
JSON

  # Sanity: the stub install alone would create the duplicate.
  (cd "$tmpdir" && bash "${FAKE_BIN}/graphify" install --platform claude --project >/dev/null 2>&1)
  assert [ -e "$tmpdir/.claude/skills/graphify/SKILL.md" ]

  STORAGE_ROOT="$tmpdir/graphify-storage" run bash "$INIT_TOOL" "$tmpdir"

  assert_success
  # The CLI's unnamespaced copy must not survive init.
  refute [ -e "$tmpdir/.claude/skills/graphify" ]

  rm -rf "$tmpdir"
}

# ── _graphify_ensure_skill: version-matched generated skill ──────────────────
# The CLI ships the skill for its own release; dev-bot's committed skill drifts
# as the CLI is upgraded. The generator rebuilds it into
# <DEV_BOT_ROOT>/storage/graphify/skills — dev-bot's frontmatter + the package's
# generic skill.md body and references — stamped with the CLI version, and
# leaves the committed skill as the fallback when the package is unavailable.
setup_ensure_skill() {
  SKILL_ROOT="$(mktemp -d)"
  mkdir -p "${SKILL_ROOT}/src/agentic/graphify/skills"
  cat > "${SKILL_ROOT}/src/agentic/graphify/skills/SKILL.md" <<'EOF'
---
name: devbot:graphify
description: "dev-bot bundled fallback"
trigger: /graphify
---

# /graphify

bundled fallback body
EOF

  GRAPHIFY_PKG="${SKILL_ROOT}/pkg"
  mkdir -p "${GRAPHIFY_PKG}/skills/opencode/references"
  cat > "${GRAPHIFY_PKG}/skill.md" <<'EOF'
---
name: graphify
description: "package skill"
trigger: /graphify
---

# /graphify

package body v9
EOF
  printf 'ref body\n' > "${GRAPHIFY_PKG}/skills/opencode/references/query.md"

  # Replace the shared echo stub with a version-reporting CLI.
  cat > "${FAKE_BIN}/graphify" <<'EOF'
#!/usr/bin/env bash
[[ "${1:-}" == "--version" ]] && { echo "graphify 9.9.9"; exit 0; }
exit 0
EOF
  chmod +x "${FAKE_BIN}/graphify"

  export DEV_BOT_ROOT="${SKILL_ROOT}"
  export GRAPHIFY_PACKAGE_DIR="${GRAPHIFY_PKG}"
  # shellcheck source=../functions.sh
  source "${MODULE_DIR}/functions.sh"
}

@test "_graphify_ensure_skill: regenerates the skill from the installed package" {
  setup_ensure_skill

  run _graphify_ensure_skill
  assert_success

  local out="${SKILL_ROOT}/storage/graphify/skills"
  assert [ -f "${out}/SKILL.md" ]
  assert [ -f "${out}/VERSION" ]
  assert [ -f "${out}/references/query.md" ]
  assert [ -f "${out}/.devbot-generated" ] # the opt-in sentinel the farm checks

  run cat "${out}/VERSION"
  assert_output "9.9.9"

  run cat "${out}/SKILL.md"
  assert_output --partial "name: devbot:graphify" # dev-bot's frontmatter is kept
  assert_output --partial "package body v9"       # the package body is adopted
  refute_output --partial "package skill"         # the package frontmatter is dropped
  refute_output --partial "bundled fallback body" # the fallback body is not used
}

@test "_graphify_ensure_skill: no-op when the store already matches (no rewrite)" {
  setup_ensure_skill
  _graphify_ensure_skill
  local out="${SKILL_ROOT}/storage/graphify/skills"
  local before after
  before="$(ls -i "${out}/SKILL.md")"

  run _graphify_ensure_skill
  assert_success
  # A real no-op does not re-swap the dir, so the inode is unchanged.
  after="$(ls -i "${out}/SKILL.md")"
  [ "${before}" = "${after}" ]
}

@test "_graphify_ensure_skill: writes nothing when the package ships no skill" {
  setup_ensure_skill
  rm -f "${GRAPHIFY_PKG}/skill.md"

  run _graphify_ensure_skill
  assert_failure
  assert [ ! -e "${SKILL_ROOT}/storage/graphify/skills" ]
}

@test "_graphify_ensure_skill: fails when the graphify CLI is absent" {
  setup_ensure_skill
  # Drop the stub AND any real graphify outside /usr/bin|/bin so the probe is
  # hermetic (the developer machine has graphify installed on PATH).
  PATH="/usr/bin:/bin"

  run _graphify_ensure_skill
  assert_failure
  assert [ ! -e "${SKILL_ROOT}/storage/graphify/skills" ]
}

@test "_graphify_ensure_skill: regenerates when dev-bot's frontmatter changes (same CLI version)" {
  setup_ensure_skill
  _graphify_ensure_skill
  local out="${SKILL_ROOT}/storage/graphify/skills"
  local before
  before="$(ls -i "${out}/SKILL.md")"

  # Same CLI version, changed committed frontmatter — must not be treated as current.
  cat > "${SKILL_ROOT}/src/agentic/graphify/skills/SKILL.md" <<'EOF'
---
name: devbot:graphify
description: "dev-bot bundled fallback v2"
trigger: /graphify
---

# /graphify

bundled fallback body
EOF

  run _graphify_ensure_skill
  assert_success
  run cat "${out}/SKILL.md"
  assert_output --partial "dev-bot bundled fallback v2"
  [ "$(ls -i "${out}/SKILL.md")" != "${before}" ]
}

@test "_graphify_ensure_skill: a failed regeneration drops the sentinel (fallback restored)" {
  setup_ensure_skill
  _graphify_ensure_skill
  local out="${SKILL_ROOT}/storage/graphify/skills"
  assert [ -f "${out}/.devbot-generated" ]

  # Force a regeneration attempt (committed frontmatter changed) with the
  # package skill gone — regeneration is impossible.
  cat > "${SKILL_ROOT}/src/agentic/graphify/skills/SKILL.md" <<'EOF'
---
name: devbot:graphify
description: "changed"
trigger: /graphify
---

# /graphify
EOF
  rm -f "${GRAPHIFY_PKG}/skill.md"

  run _graphify_ensure_skill
  assert_failure
  # Un-sentineled, so the farm serves the committed fallback instead.
  assert [ ! -e "${out}/.devbot-generated" ]
}

# The farm entry is per-skill and named after the SKILL.md `name:` (the skill id
# the host resolves) — `.agents/skills/devbot/graphify/<name>`, never the
# module-level `.../graphify` symlink of the previous shape (audit-01 FAIL-4).
@test "_graphify_relink_skill: points the farm entry at the generated skill" {
  setup_ensure_skill
  _graphify_ensure_skill
  local project="${SKILL_ROOT}/project"
  mkdir -p "${project}/.agents/skills/devbot"

  run _graphify_relink_skill "${project}"
  assert_success
  [ "$(readlink "${project}/.agents/skills/devbot/graphify/devbot:graphify")" = "${SKILL_ROOT}/storage/graphify/skills" ]
}

@test "_graphify_relink_skill: no-op when no generated skill exists" {
  setup_ensure_skill
  local project="${SKILL_ROOT}/project"
  mkdir -p "${project}/.agents/skills/devbot"

  run _graphify_relink_skill "${project}"
  assert_success
  [ "$(readlink "${project}/.agents/skills/devbot/graphify/devbot:graphify")" = "${SKILL_ROOT}/src/agentic/graphify/skills" ]
}

@test "_graphify_relink_skill: migrates the previous module-level symlink" {
  setup_ensure_skill
  local project="${SKILL_ROOT}/project"
  mkdir -p "${project}/.agents/skills/devbot"
  ln -sf "${SKILL_ROOT}/src/agentic/graphify/skills" "${project}/.agents/skills/devbot/graphify"

  run _graphify_relink_skill "${project}"
  assert_success
  [ ! -L "${project}/.agents/skills/devbot/graphify" ]
  [ "$(readlink "${project}/.agents/skills/devbot/graphify/devbot:graphify")" = "${SKILL_ROOT}/src/agentic/graphify/skills" ]
}

@test "_graphify_relink_skill: falls back to the committed skill when the store is unsentineled" {
  setup_ensure_skill
  _graphify_ensure_skill
  rm -f "${SKILL_ROOT}/storage/graphify/skills/.devbot-generated"
  local project="${SKILL_ROOT}/project"
  mkdir -p "${project}/.agents/skills/devbot"

  run _graphify_relink_skill "${project}"
  assert_success
  [ "$(readlink "${project}/.agents/skills/devbot/graphify/devbot:graphify")" = "${SKILL_ROOT}/src/agentic/graphify/skills" ]
}

# ── Source scope helpers ──────────────────────────────────────────────────────
# The scope must be a managed block in .graphifyignore using BARE negations:
# graphify's parser matches `!/src` against nothing, so a leading-slash negation
# silently indexes zero files. The block is terminal, so re-writing it can also
# heal the truncated tails the retired git-hook writer left behind.

setup_scope() {
  # shellcheck source=../functions.sh
  source "${MODULE_DIR}/functions.sh"
  SCOPE_PROJECT="$(mktemp -d)"
}

@test "_graphify_detect_scope: src, app, both, none" {
  setup_scope
  mkdir -p "${SCOPE_PROJECT}/src"
  run _graphify_detect_scope "${SCOPE_PROJECT}"
  assert_output "src"

  mkdir -p "${SCOPE_PROJECT}/app"
  run _graphify_detect_scope "${SCOPE_PROJECT}"
  assert_output "both"

  rmdir "${SCOPE_PROJECT}/src"
  run _graphify_detect_scope "${SCOPE_PROJECT}"
  assert_output "app"

  rmdir "${SCOPE_PROJECT}/app"
  run _graphify_detect_scope "${SCOPE_PROJECT}"
  assert_output "none"

}

@test "_graphify_write_source_scope: creates a bare-negation block for src" {
  setup_scope
  mkdir -p "${SCOPE_PROJECT}/src"

  run _graphify_write_source_scope "${SCOPE_PROJECT}"
  assert_success

  run grep -Fx '/*' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success
  run grep -Fx '!src' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success
  run grep -Fx '!/src' "${SCOPE_PROJECT}/.graphifyignore"
  assert_failure

}

@test "_graphify_write_source_scope: indexes nothing when neither src nor app exists" {
  setup_scope

  run _graphify_write_source_scope "${SCOPE_PROJECT}"
  assert_success

  run grep -Fx '/*' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success
  run grep -F '!src' "${SCOPE_PROJECT}/.graphifyignore"
  assert_failure
  run grep -F '!app' "${SCOPE_PROJECT}/.graphifyignore"
  assert_failure

  local expected=$'# ── SOURCE SCOPE (auto) ──\n# No src/ or app/ found — graphify indexes nothing; disable the module\n/*\n# ── END SOURCE SCOPE ──'
  run cat "${SCOPE_PROJECT}/.graphifyignore"
  assert_output "${expected}"
}

@test "_graphify_write_source_scope: re-includes both src and app when both exist" {
  setup_scope
  mkdir -p "${SCOPE_PROJECT}/src" "${SCOPE_PROJECT}/app"

  run _graphify_write_source_scope "${SCOPE_PROJECT}"
  assert_success

  run grep -Fx '!src' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success
  run grep -Fx '!app' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success

  run grep -Fx '/*' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success
}

@test "_graphify_write_source_scope: preserves content before the block" {
  setup_scope
  mkdir -p "${SCOPE_PROJECT}/src"
  printf '# custom head\ncomposer\n' > "${SCOPE_PROJECT}/.graphifyignore"

  run _graphify_write_source_scope "${SCOPE_PROJECT}"
  assert_success

  run grep -Fx '# custom head' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success
  run grep -Fx 'composer' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success
  run grep -Fx '!src' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success

}

@test "_graphify_write_source_scope: replaces a broken block and drops its stray tail" {
  setup_scope
  mkdir -p "${SCOPE_PROJECT}/src"
  {
    printf '# custom head\n'
    printf '# ── SOURCE SCOPE (auto) ──\n'
    printf '# Index only src/\n/*\n!/src\n/src/graphify-out\n'
    printf 'grap# ── # ── END SOURCE SCOP\n ──\n\n'
  } > "${SCOPE_PROJECT}/.graphifyignore"

  run _graphify_write_source_scope "${SCOPE_PROJECT}"
  assert_success

  run grep -Fx '# custom head' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success
  run grep -Fx '!src' "${SCOPE_PROJECT}/.graphifyignore"
  assert_success
  run grep -F '!/src' "${SCOPE_PROJECT}/.graphifyignore"
  assert_failure
  run grep -F 'grap#' "${SCOPE_PROJECT}/.graphifyignore"
  assert_failure
  run grep -Fx ' ──' "${SCOPE_PROJECT}/.graphifyignore"
  assert_failure

  # Exactly one managed block survives.
  run grep -cF '── SOURCE SCOPE (auto) ──' "${SCOPE_PROJECT}/.graphifyignore"
  assert_output "1"

}

@test "_graphify_write_source_scope: is idempotent" {
  setup_scope
  mkdir -p "${SCOPE_PROJECT}/src"
  printf '# custom head\ncomposer\n' > "${SCOPE_PROJECT}/.graphifyignore"

  _graphify_write_source_scope "${SCOPE_PROJECT}" >/dev/null
  cp "${SCOPE_PROJECT}/.graphifyignore" "${SCOPE_PROJECT}/.first"
  _graphify_write_source_scope "${SCOPE_PROJECT}" >/dev/null

  run diff -q "${SCOPE_PROJECT}/.first" "${SCOPE_PROJECT}/.graphifyignore"
  assert_success

}

@test "_graphify_write_source_scope: is idempotent from a clean directory" {
  setup_scope
  mkdir -p "${SCOPE_PROJECT}/src"

  # No pre-created .graphifyignore: run 1 takes the create path, run 2 the
  # update path. Both must emit identical bytes.
  _graphify_write_source_scope "${SCOPE_PROJECT}" >/dev/null
  cp "${SCOPE_PROJECT}/.graphifyignore" "${SCOPE_PROJECT}/.first"
  _graphify_write_source_scope "${SCOPE_PROJECT}" >/dev/null

  run diff -q "${SCOPE_PROJECT}/.first" "${SCOPE_PROJECT}/.graphifyignore"
  assert_success

}

@test "_graphify_write_source_scope: fails gracefully on a read-only project dir" {
  [[ "${EUID}" -eq 0 ]] && skip "root bypasses directory permissions"
  setup_scope
  mkdir -p "${SCOPE_PROJECT}/src"
  chmod 0555 "${SCOPE_PROJECT}"

  run _graphify_write_source_scope "${SCOPE_PROJECT}"
  assert_failure

  chmod 0755 "${SCOPE_PROJECT}"
}

@test "_graphify_ensure_placeholder_graph: writes an empty graph when missing" {
  setup_scope

  run _graphify_ensure_placeholder_graph "${SCOPE_PROJECT}"
  assert_success

  run cat "${SCOPE_PROJECT}/graphify-out/graph.json"
  assert_output '{"directed": true, "multigraph": false, "graph": {}, "nodes": [], "links": []}'

}

@test "_graphify_ensure_placeholder_graph: leaves an existing graph untouched" {
  setup_scope
  mkdir -p "${SCOPE_PROJECT}/graphify-out"
  printf '{"nodes":[1]}\n' > "${SCOPE_PROJECT}/graphify-out/graph.json"

  run _graphify_ensure_placeholder_graph "${SCOPE_PROJECT}"
  assert_success

  run cat "${SCOPE_PROJECT}/graphify-out/graph.json"
  assert_output '{"nodes":[1]}'

}

# ── mcp pin and its install gate ─────────────────────────────────────────────
# The tool env is pinned to mcp 1.x because the serve shim wires tools/call and
# tools/list through Server.request_handlers, which 2.x renamed; the gateway
# images pin mcp<2 too. Probing `mcp.__version__` cannot report drift: the
# attribute does not exist in 1.x, so the check raised AttributeError, read a
# CORRECT env as broken, and force-installed on every run without ever printing
# its OK line.

setup_mcp_gate() {
  # shellcheck source=../functions.sh
  source "${MODULE_DIR}/functions.sh"
  GATE_ROOT="$(mktemp -d)"
  mkdir -p "${GATE_ROOT}/storage/secrets" "${GATE_ROOT}/dists" "${GATE_ROOT}/bin"
  # Stand-in interpreter: PYTHONPATH points importlib.metadata at the dist-info
  # below, so the probe runs for real with no mcp installed here.
  printf '#!/usr/bin/env bash\nPYTHONPATH="%s" exec python3 "$@"\n' "${GATE_ROOT}/dists" \
    > "${GATE_ROOT}/python"
  chmod +x "${GATE_ROOT}/python"
  # The record is plain text holding that path, as install.sh writes it — the
  # interpreter is the executable, never the record itself.
  printf '%s' "${GATE_ROOT}/python" > "${GATE_ROOT}/storage/secrets/graphify-python"
  # A uv that answers nothing, so a resolution miss cannot reach a real tool env.
  printf '#!/usr/bin/env bash\nexit 0\n' > "${GATE_ROOT}/bin/uv"
  chmod +x "${GATE_ROOT}/bin/uv"
  export DEV_BOT_ROOT="${GATE_ROOT}"
  PATH="${GATE_ROOT}/bin:${PATH}"
}

seed_mcp_dist() { # <version>
  local dir="${GATE_ROOT}/dists/mcp-$1.dist-info"
  mkdir -p "${dir}"
  printf 'Metadata-Version: 2.1\nName: mcp\nVersion: %s\n' "$1" > "${dir}/METADATA"
}

@test "_graphify_mcp_is_v1: true when the tool env carries mcp 1.x" {
  setup_mcp_gate
  seed_mcp_dist 1.30.0

  run _graphify_mcp_is_v1
  assert_success
}

@test "_graphify_mcp_is_v1: false when the tool env moved to mcp 2.x" {
  setup_mcp_gate
  seed_mcp_dist 2.3.0

  run _graphify_mcp_is_v1
  # Status 1, not merely "non-zero": 127 would mean the helper never ran.
  [ "$status" -eq 1 ]
}

@test "_graphify_mcp_is_v1: false when no interpreter resolves" {
  setup_mcp_gate
  seed_mcp_dist 1.30.0
  # No record and a uv that answers with nothing: the gate must report the
  # unknown env instead of assuming it is fine.
  rm -f "${GATE_ROOT}/storage/secrets/graphify-python"

  run _graphify_mcp_is_v1
  [ "$status" -eq 1 ]
}

@test "_graphify_mcp_is_v1: false when uv is absent and nothing is recorded" {
  setup_mcp_gate
  seed_mcp_dist 1.30.0
  rm -f "${GATE_ROOT}/storage/secrets/graphify-python"
  # A bin dir carrying what the helper needs but deliberately no uv, so the
  # `command -v uv` guard is the branch under test.
  local bin="${GATE_ROOT}/bin"
  mkdir -p "${bin}"
  rm -f "${bin}/uv"
  ln -s "$(command -v python3)" "${bin}/python3"
  ln -s "$(command -v tail)" "${bin}/tail"
  local saved_path="$PATH"
  PATH="${bin}"

  # Called directly: bats' `run` needs binaries this PATH hides.
  local status=0
  _graphify_mcp_is_v1 || status=$?
  PATH="$saved_path"
  [ "$status" -eq 1 ]
}

# Runs the real install.sh/update.sh against stubbed uv and graphify, so the gate
# is observed through its effect — reinstalling or skipping — not its source text.
setup_install_gate() { # <mcp-version-in-tool-env>
  GATE_ROOT="$(mktemp -d)"
  UV_LOG="${GATE_ROOT}/uv.log"
  mkdir -p "${GATE_ROOT}/storage/secrets" "${GATE_ROOT}/dists" "${GATE_ROOT}/bin" "${GATE_ROOT}/home"
  : > "${UV_LOG}"
  seed_mcp_dist "$1"
  # Stand-in interpreter: PYTHONPATH points importlib.metadata at the dist-info.
  printf '#!/usr/bin/env bash\nPYTHONPATH="%s" exec python3 "$@"\n' "${GATE_ROOT}/dists" \
    > "${GATE_ROOT}/python"
  chmod +x "${GATE_ROOT}/python"
  cat > "${GATE_ROOT}/bin/uv" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "${UV_LOG}"
[[ "\$1 \$2" == "tool install" && -n "\${UV_FAIL_INSTALL:-}" ]] && exit 1
[[ "\$1 \$2" == "tool run" ]] && printf '%s\n' "${GATE_ROOT}/python"
exit 0
EOF
  printf '#!/usr/bin/env bash\nprintf "graphify 0.9.115\\n"\n' > "${GATE_ROOT}/bin/graphify"
  chmod +x "${GATE_ROOT}/bin/uv" "${GATE_ROOT}/bin/graphify"
  export DEV_BOT_ROOT="${GATE_ROOT}"
  # HOME is redirected because install.sh prepends $HOME/.local/bin to PATH,
  # which would otherwise put a real uv and graphify back in front of the stubs.
  export HOME="${GATE_ROOT}/home"
  PATH="${GATE_ROOT}/bin:${PATH}"
}

@test "install.sh reinstalls when the tool env moved to mcp 2.x" {
  setup_install_gate 2.3.0

  run bash "${MODULE_DIR}/install.sh"
  assert_output --partial "mcp is not 1.x"

  run grep -F -- 'tool install graphifyy --with mcp<2 --force' "${UV_LOG}"
  assert_success
}

@test "install.sh leaves a healthy mcp 1.x env alone" {
  setup_install_gate 1.30.0

  run bash "${MODULE_DIR}/install.sh"
  assert_output --partial "Graphify ("
  refute_output --partial "mcp is not 1.x"

  run grep -c -F -- 'tool install' "${UV_LOG}"
  [ "$output" -eq 0 ]
}

@test "update.sh fails when the mcp pin cannot be restored" {
  setup_install_gate 1.30.0
  # The upgrade succeeds, the pinned reinstall fails: reporting the upgrade as
  # successful would leave an unpinned env the gate reinstalls on every run.
  export UV_FAIL_INSTALL=1

  run bash "${MODULE_DIR}/update.sh"
  assert_failure
  assert_output --partial "could not restore the mcp<2 pin"
}
