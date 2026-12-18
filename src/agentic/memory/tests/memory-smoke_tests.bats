#!/usr/bin/env bats
# =============================================================================
# src/agentic/memory/tests/memory-smoke_tests.bats
# Smoke tests for init.sh scaffolding and skill file integrity.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  FIXTURES="$BATS_TEST_TMPDIR"   # per-test; no shared fixtures dir (parallel-safe)
  # Neutral init.sh tests must not depend on the host's live engine pin:
  # the default engine is md-search, which would run a real md-search build of
  # the actual global store on a default host. Pin qmd here; the keyword/semantic
  # tests override with a sandboxed DEV_BOT_ROOT + provider env.
  export DEVBOT_MEMORY_SEARCH_PROVIDER=qmd
  # init.sh registers the shared collection through the real qmd CLI. qmd reads
  # its collection config from QMD_CONFIG_DIR and its index cache from
  # XDG_CACHE_HOME — without both sandboxed, `qmd collection add` writes into the
  # developer's own ~/.config/qmd/index.yml. Per-test dirs keep it hermetic.
  export QMD_CONFIG_DIR="$BATS_TEST_TMPDIR/qmd-config"
  export XDG_CACHE_HOME="$BATS_TEST_TMPDIR/qmd-cache"
  mkdir -p "$QMD_CONFIG_DIR" "$XDG_CACHE_HOME"
  # init self-heals a missing engine CLI by running its installer; when the host
  # has no qmd, provide a stateful stub so the suite stays hermetic (no npm) and
  # collection-registration assertions still observe the registration.
  if ! command -v qmd >/dev/null 2>&1; then
    mkdir -p "$BATS_TEST_TMPDIR/stubbin"
    export QMD_STUB_STATE="$BATS_TEST_TMPDIR/qmd-stub-state"
    : > "$QMD_STUB_STATE"
    cat > "$BATS_TEST_TMPDIR/stubbin/qmd" <<'SCRIPT'
#!/usr/bin/env bash
state="${QMD_STUB_STATE:?}"
case "${1:-} ${2:-}" in
  "--version ") echo "qmd stub" ;;
  "collection show")
    name="${3:-}"
    if [[ -n "$name" ]] && grep -qxF "$name" "$state" 2>/dev/null; then
      echo "Collection: $name"
      echo "  Path: $(cat "${state}.root" 2>/dev/null || echo /nonexistent)"
    else
      exit 1
    fi
    ;;
  "collection add")
    shift 2
    path=""
    name=""
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --name) name="${2:-}"; shift 2 ;;
        *) [[ -z "$path" ]] && path="$1"; shift ;;
      esac
    done
    [[ -n "$name" ]] || exit 1
    echo "$name" >> "$state"
    printf '%s' "$path" > "${state}.root"
    ;;
  "collection remove")
    name="${3:-}"
    if [[ -n "$name" ]]; then
      grep -vxF "$name" "$state" > "${state}.tmp" 2>/dev/null || true
      mv "${state}.tmp" "$state"
    fi
    ;;
  *) ;;
esac
exit 0
SCRIPT
    chmod +x "$BATS_TEST_TMPDIR/stubbin/qmd"
    export PATH="$BATS_TEST_TMPDIR/stubbin:$PATH"
  fi
}

# ── Scenarios: one init run per distinct input ────────────────────────────────
# init.sh scaffolds the vault, so its result is a tree — and most of the tests
# below only read that tree to assert one property. A scenario is one init run
# per input, shared by the tests that read it; the input is what the seed writes
# before init, and the env pins above are identical for every test here, so one
# run produces the same tree each of them would have produced.
load "${BATS_TEST_DIRNAME}/../../../_shared/tests/lib/scenario"

_build_memory_scenario() {
  local name="$1" dir="$2"
  case "${name}" in
    default) ;;
    retired-manifests)
      mkdir -p "${dir}/.agents/memory/active"
      echo "# stale" >"${dir}/.agents/memory/active/preemptive-skill-loading-list.md"
      echo "# stale" >"${dir}/.agents/memory/active/preemptive-skill-loading.md"
      ;;
    existing-exclude)
      mkdir -p "${dir}/.git/info"
      echo "vendor/" >"${dir}/.git/info/exclude"
      echo "node_modules/" >>"${dir}/.git/info/exclude"
      ;;
    *) fail "unknown scenario '${name}'" ;;
  esac
  bash "${MODULE_DIR}/init.sh" "${dir}"
}

scenario() { scenario_once "$1" _build_memory_scenario; }
scenario_copy() { scenario_copy_once "$1" _build_memory_scenario; }

# ── init.sh scaffold ──────────────────────────────────────────────────────────

@test "init.sh: scaffolds full vault directory structure" {
  scenario default
  scenario_output default
  assert_output --partial "Vault scaffolded"

  # Verify core directories exist
  local vault="${SCENARIO}/.agents/memory"
  [[ -d "$vault/latent/PDRs"       ]] || fail "latent/PDRs/ missing"
  [[ -d "$vault/latent/ADRs"       ]] || fail "latent/ADRs/ missing"
  [[ -d "$vault/latent/learnings"    ]] || fail "latent/learnings/ missing"
  [[ -d "$vault/latent/global"     ]] || fail "latent/global/ missing"
  [[ -d "$vault/work/todo"         ]] || fail "work/todo/ missing"
  [[ -d "$vault/work/active"       ]] || fail "work/active/ missing"
  [[ -d "$vault/work/archive"      ]] || fail "work/archive/ missing"
  [[ -d "$vault/reference"         ]] || fail "reference/ missing"
  [[ -d "$vault/thinking"          ]] || fail "thinking/ missing"
  [[ -d "$vault/active"           ]] || fail "active/ missing"

  # Verify .gitkeep files
  [[ -f "$vault/work/todo/.gitkeep"    ]] || fail "work/todo/.gitkeep missing"
  [[ -f "$vault/work/active/.gitkeep"  ]] || fail "work/active/.gitkeep missing"
  [[ -f "$vault/work/archive/.gitkeep" ]] || fail "work/archive/.gitkeep missing"
  [[ -f "$vault/reference/.gitkeep"    ]] || fail "reference/.gitkeep missing"
  [[ -f "$vault/thinking/.gitkeep"     ]] || fail "thinking/.gitkeep missing"

  # Verify .git/info/exclude was created
  local exclude="${SCENARIO}/.git/info/exclude"
  [[ -f "$exclude" ]] || fail ".git/info/exclude not created"
  grep -qF "# >>> DEVBOT - memory" "$exclude" || fail "Missing DEVBOT section in .git/info/exclude"
}

@test "init.sh: idempotent — re-running does not error" {
  # The shared tree is what the first run produced; this asserts the second.
  scenario_copy default

  run bash "$MODULE_DIR/init.sh" "$SCENARIO"
  assert_success
}

@test "init.sh: re-run preserves curated content without a cp -n portability warning" {
  scenario_copy default

  local vault="${SCENARIO}/.agents/memory"
  printf 'curated per-project content\n' >"$vault/active/memory.md"

  run bash "$MODULE_DIR/init.sh" "$SCENARIO"
  assert_success

  # audit-80 N6: `cp -n` is non-portable and warns on some coreutils.
  refute_output --partial "non-portable"

  run cat "$vault/active/memory.md"
  assert_output "curated per-project content"
  # A nested template file inside an existing dir is still seeded.
  [[ -f "$vault/work/todo/.gitkeep" ]] || fail "nested .gitkeep missing after re-run"
}

# ── audit-25 F6: global memory store wiring ───────────────────────────────────
# The global store was unreachable on a fresh macOS install: no
# .agents/memory/latent/global symlink and no QMD collection. The scaffold
# code exists, but no test asserted the symlink TARGET or the collection
# registration — the old -d check dereferences the symlink and passes even
# when the target is wrong or missing.

@test "init.sh: latent/global symlink points at the dev-bot central store" {
  # The store is tracked, so every checkout has it; resolve it through
  # DEV_BOT_ROOT, which a worktree session inherits from the main checkout.
  local store="${DEV_BOT_ROOT:-${MODULE_DIR}/../../..}/storage/global-memories"
  [[ -d "${store}" ]] || skip "no checkouts under DEV_BOT_ROOT: ${store}"
  scenario default

  local link="${SCENARIO}/.agents/memory/latent/global"
  [[ -L "$link" ]] || fail "latent/global is not a symlink"
  local expected
  expected="$(cd "${store}" && pwd)"
  local actual
  actual="$(readlink "$link")"
  [[ "$actual" == "$expected" ]] \
    || fail "latent/global -> $actual (expected $expected)"

  # The target must actually exist — a dangling symlink is a silent failure.
  [[ -d "$expected" ]] || fail "global store target missing: $expected"
  [[ -d "$link" ]] || fail "latent/global does not resolve to a directory"
}

@test "init.sh: re-run preserves the global symlink (idempotent)" {
  # The store is tracked, so every checkout has it; resolve it through
  # DEV_BOT_ROOT, which a worktree session inherits from the main checkout.
  local store="${DEV_BOT_ROOT:-${MODULE_DIR}/../../..}/storage/global-memories"
  [[ -d "${store}" ]] || skip "no checkouts under DEV_BOT_ROOT: ${store}"
  scenario_copy default

  run bash "$MODULE_DIR/init.sh" "$SCENARIO"
  assert_success

  local link="${SCENARIO}/.agents/memory/latent/global"
  [[ -L "$link" ]] || fail "latent/global is not a symlink after re-run"
  local expected
  expected="$(cd "${store}" && pwd)"
  local actual
  actual="$(readlink "$link")"
  [[ "$actual" == "$expected" ]] || fail "symlink target changed on re-run"
}

@test "init.sh: registers the dev-bot-global QMD collection when qmd is available" {
  command -v qmd &>/dev/null || skip "qmd not installed"

  local tmpdir
  tmpdir="$(mktemp -d "$FIXTURES/tmp.XXXXXX")"

  DEVBOT_MEMORY_SEARCH_PROVIDER=qmd run bash "$MODULE_DIR/init.sh" "$tmpdir"
  assert_success

  run qmd collection show dev-bot-global
  assert_success

  rm -rf "$tmpdir"
}

@test "init.sh: warns (not silently succeeds) when qmd collection add fails" {
  # Stub qmd to fail: the collection must be registered with the shared name
  # dev-bot-global; a stub that always fails must surface a warning, not a
  # silent success (the old '&& _ok' swallowed the error).
  local stubdir
  stubdir="$(mktemp -d "$FIXTURES/tmp.XXXXXX")"
  cat > "$stubdir/qmd" <<'SCRIPT'
#!/usr/bin/env bash
exit 1
SCRIPT
  chmod +x "$stubdir/qmd"

  local tmpdir
  tmpdir="$(mktemp -d "$FIXTURES/tmp.XXXXXX")"

  run env PATH="$stubdir:$PATH" DEVBOT_MEMORY_SEARCH_PROVIDER=qmd \
    bash "$MODULE_DIR/init.sh" "$tmpdir"
  assert_success
  assert_output --partial "WARN"
  assert_output --partial "dev-bot-global"

  rm -rf "$tmpdir" "$stubdir"
}

@test "qmd init: restores the previous collection and fails when migration add fails" {
  local stubdir tmpdir project old_path state
  stubdir="$(mktemp -d "$FIXTURES/tmp.XXXXXX")"
  tmpdir="$(mktemp -d "$FIXTURES/tmp.XXXXXX")"
  project="$tmpdir/project with spaces"
  old_path="$project/.agents/memory"
  state="$tmpdir/collection-path"
  mkdir -p "$project/.agents/memory/latent" "$old_path"
  printf '{"project_name":"configured-project"}\n' > "$project/.devbot.project.jsonc"
  printf '%s\n' "$old_path" > "$state"
  cat > "$stubdir/qmd" <<'SCRIPT'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in
  "--version ") echo "qmd test" ;;
  "collection show")
    if [[ "${QMD_FAIL_VERIFY:-0}" == "1" && "$(cat "$QMD_STATE" 2>/dev/null || true)" == "${QMD_TARGET}" ]]; then
      exit 1
    fi
    path="$(cat "$QMD_STATE" 2>/dev/null || true)"
    [[ -n "$path" ]] || exit 1
    printf 'Path: %s\n' "$path"
    ;;
  "collection remove")
    : > "$QMD_STATE"
    ;;
  "collection add")
    if [[ "${3:-}" == "${QMD_TARGET}" && "${QMD_FAIL_TARGET_ADD:-0}" == "1" ]]; then
      exit 1
    fi
    printf '%s\n' "${3:-}" > "$QMD_STATE"
    ;;
  "context list") ;;
esac
SCRIPT
  chmod +x "$stubdir/qmd"

  run env PATH="$stubdir:$PATH" QMD_STATE="$state" \
    QMD_TARGET="$project/.agents/memory/latent" QMD_FAIL_TARGET_ADD=1 \
    bash "$MODULE_DIR/../qmd/init.sh" "$project"

  assert_failure
  assert_output --partial "Could not migrate collection"
  [[ "$(cat "$state")" == "$old_path" ]]

  run env PATH="$stubdir:$PATH" QMD_STATE="$state" \
    QMD_TARGET="$project/.agents/memory/latent" \
    bash "$MODULE_DIR/../qmd/init.sh" "$project"

  assert_success
  [[ "$(cat "$state")" == "$project/.agents/memory/latent" ]]

  printf '%s\n' "$old_path" > "$state"
  run env PATH="$stubdir:$PATH" QMD_STATE="$state" \
    QMD_TARGET="$project/.agents/memory/latent" QMD_FAIL_VERIFY=1 \
    bash "$MODULE_DIR/../qmd/init.sh" "$project"

  assert_failure
  assert_output --partial "Could not migrate collection"
  [[ "$(cat "$state")" == "$old_path" ]]

  rm -rf "$tmpdir" "$stubdir"
}

@test "init.sh: builds the mdctx global index when provider is mdctx" {
  # Under the mdctx engine the global store is indexed at a sandboxed
  # DEV_BOT_ROOT/storage/.mdctx — hermetic regardless of any real index.
  command -v mdctx &>/dev/null || skip "mdctx not installed"
  command -v python3 &>/dev/null || skip "python3 not installed"

  local devroot
  devroot="$(mktemp -d "$FIXTURES/tmp.XXXXXX")"
  mkdir -p "$devroot/storage/global-memories"
  printf -- '---\ntitle: Global Smoke\n---\n\n# Body\n' > "$devroot/storage/global-memories/smoke.md"

  local tmpdir
  tmpdir="$(mktemp -d "$FIXTURES/tmp.XXXXXX")"

  run env DEV_BOT_ROOT="$devroot" DEVBOT_MEMORY_SEARCH_PROVIDER=mdctx \
    bash "$MODULE_DIR/init.sh" "$tmpdir"
  assert_success
  assert_output --partial "mdctx global index written"

  local index="$devroot/storage/.mdctx/context-index.json"
  [[ -f "$index" ]] || fail "mdctx global index not written at $index"

  rm -rf "$tmpdir" "$devroot"
}

@test "init.sh: warns when provider is mdctx and the install fails" {
  command -v python3 &>/dev/null || skip "python3 not installed"

  local devroot
  devroot="$(mktemp -d "$FIXTURES/tmp.XXXXXX")"
  mkdir -p "$devroot/storage/global-memories"

  local tmpdir
  tmpdir="$(mktemp -d "$FIXTURES/tmp.XXXXXX")"

  # Strip the real mdctx dir from PATH so the install path is exercised
  # regardless of the host's mdctx install; a failing npm stub keeps it
  # hermetic.
  local mdctx_dir filtered_path dir stubdir
  mdctx_dir="$(dirname "$(command -v mdctx 2>/dev/null)")"
  stubdir="$(mktemp -d "$FIXTURES/tmp.XXXXXX")"
  cat > "$stubdir/npm" <<'SCRIPT'
#!/usr/bin/env bash
exit 1
SCRIPT
  chmod +x "$stubdir/npm"
  filtered_path=""
  while IFS= read -r -d: dir; do
    [[ -n "$dir" && "$dir" != "$mdctx_dir" && "$dir" != "$stubdir" ]] || continue
    filtered_path="${filtered_path:+$filtered_path:}$dir"
  done <<< "${PATH}:"

  run env PATH="$stubdir:$filtered_path" HOME="$tmpdir" DEV_BOT_ROOT="$devroot" \
    DEVBOT_MEMORY_SEARCH_PROVIDER=mdctx bash "$MODULE_DIR/init.sh" "$tmpdir"
  assert_success
  assert_output --partial "mdctx not installed — skipping global index build"

  rm -rf "$tmpdir" "$devroot" "$stubdir"
}

@test "init.sh: removes retired preemptive skill loading manifests" {
  scenario_copy retired-manifests
  local active="${SCENARIO}/.agents/memory/active"

  [ ! -e "$active/preemptive-skill-loading-list.md" ] || fail "list manifest was not removed"
  [ ! -e "$active/preemptive-skill-loading.md" ] || fail "legacy manifest was not removed"
  # The same sweep must not disturb the rest of the vault.
  [ -f "$active/ignore.md" ] || fail "unrelated active file was not scaffolded"

  # A dangling symlink at a retired name is swept too, and a second run is a no-op.
  ln -s "$SCENARIO/missing-target" "$active/preemptive-skill-loading-list.md"
  run bash "$MODULE_DIR/init.sh" "$SCENARIO"
  assert_success
  [ ! -L "$active/preemptive-skill-loading-list.md" ] || fail "dangling symlink was not removed"
}

@test "init.sh: creates .git/info/exclude with DEVBOT memory section" {
  scenario default
  scenario_output default

  assert_output --partial ".git/info/exclude"

  local exclude="${SCENARIO}/.git/info/exclude"
  [[ -f "$exclude" ]] || fail ".git/info/exclude not created"

  grep -qF "# >>> DEVBOT - memory" "$exclude" || fail "Missing DEVBOT start marker"
  grep -qF ".agents/memory/thinking" "$exclude" || fail "Missing thinking/ entry"
  grep -qF ".agents/memory/work" "$exclude" || fail "Missing work/ entry"
  grep -qF "# <<< DEVBOT - memory" "$exclude" || fail "Missing DEVBOT end marker"
}

@test "init.sh: .git/info/exclude is idempotent — re-running replaces section cleanly" {
  # The shared tree is the result of the first run; this runs the second.
  scenario_copy default
  local exclude="${SCENARIO}/.git/info/exclude"

  # Verify exactly one section after first run
  local count1
  count1="$(grep -c "# >>> DEVBOT - memory" "$exclude" 2>/dev/null || echo 0)"
  [[ "$count1" -eq 1 ]] || fail "Expected 1 DEVBOT section after first run, got $count1"

  # Second run — should replace (not duplicate)
  run bash "$MODULE_DIR/init.sh" "$SCENARIO"
  assert_success
  assert_output --partial ".git/info/exclude updated"

  # Count DEVBOT markers after second run — should still be exactly 1
  local count2
  count2="$(grep -c "# >>> DEVBOT - memory" "$exclude" 2>/dev/null || echo 0)"
  [[ "$count2" -eq 1 ]] || fail "DEVBOT section was duplicated (expected 1, got $count2)"
}

@test "init.sh: appends to existing .git/info/exclude without removing existing content" {
  scenario existing-exclude
  local exclude="${SCENARIO}/.git/info/exclude"

  # Original entries preserved
  grep -q "^vendor/$" "$exclude" || fail "Original vendor/ entry lost"
  grep -q "^node_modules/$" "$exclude" || fail "Original node_modules/ entry lost"

  # New DEVBOT section added
  grep -qF "# >>> DEVBOT - memory" "$exclude" || fail "DEVBOT section not appended"
}

# ── Skill file validation ─────────────────────────────────────────────────────

@test "skill files: the on-disk skills match the module manifest" {
  # The docs.md front-matter `skills:` array is the manifest that drives the
  # generated module page — assert the on-disk skill directories match it, so
  # adding or removing a skill needs no hand-edited count here.
  local declared actual
  declared="$(sed -n 's/^skills: \[\(.*\)\]$/\1/p' "$MODULE_DIR/docs.md" \
    | tr ',' '\n' | tr -d ' "' | sed '/^$/d' | sort)"
  actual="$(find "$MODULE_DIR/skills" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | sort)"
  [[ -n "$declared" ]] || fail "No skills: manifest found in $MODULE_DIR/docs.md"
  [[ "$declared" == "$actual" ]] || fail "Manifest skills and on-disk skill dirs differ; declared=[$(echo "$declared" | tr '\n' ' ')] actual=[$(echo "$actual" | tr '\n' ' ')]"
}

@test "skill files: all SKILL.md files are non-empty" {
  local files
  files="$(find "$MODULE_DIR/skills" -name 'SKILL.md' -type f)"
  for f in $files; do
    local size
    size="$(stat -c%s "$f" 2>/dev/null || stat -f%z "$f" 2>/dev/null)"
    [[ "$size" -gt 0 ]] || fail "Empty file: $f"
  done
}

@test "skill files: all SKILL.md files start with valid YAML frontmatter (---)" {
  local files
  files="$(find "$MODULE_DIR/skills" -name 'SKILL.md' -type f)"
  for f in $files; do
    local first_line
    first_line="$(head -1 "$f")"
    [[ "$first_line" == "---" ]] || fail "Missing YAML frontmatter delimiter in $f (first line: $first_line)"
  done
}

@test "skill files: all SKILL.md have a name field in frontmatter" {
  local files
  files="$(find "$MODULE_DIR/skills" -name 'SKILL.md' -type f)"
  for f in $files; do
    grep -q '^name:' "$f" || fail "Missing 'name:' field in $f"
  done
}

@test "skill files: all SKILL.md have a description field in frontmatter" {
  local files
  files="$(find "$MODULE_DIR/skills" -name 'SKILL.md' -type f)"
  for f in $files; do
    grep -q '^description:' "$f" || fail "Missing 'description:' field in $f"
  done
}
