#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/module_script_tests.bats
# Tests for _run_module_script, its wrappers, and _collect_module_scripts.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SANDBOX_DIR="$(mktemp -d)"

  command -v python3 &>/dev/null || skip "python3 not installed"

  export MOCK_DISABLED_MODULES="[]"
  export DEV_BOT_ROOT="${SANDBOX_DIR}"
}

teardown() {
  rm -rf "${SANDBOX_DIR}" 2>/dev/null || true
}

# ── Helpers ────────────────────────────────────────────────────────────────

# Source the real shared library, then override _devbot_get_disabled_modules
# with a mock that returns MOCK_DISABLED_MODULES.
_source_lib() {
  # shellcheck source=../functions.sh
  source "${PROJECT_ROOT}/src/_shared/functions.sh"

  # Override with test-controlled mock
  # shellcheck disable=SC2317
  _devbot_get_disabled_modules() {
    echo "${MOCK_DISABLED_MODULES:-[]}"
  }
}

# Create a module directory with an optional script.
# Usage: _add_module <base_dir> <name> [script_name] [script_body]
_add_module() {
  local base_dir="$1"
  local name="$2"
  local script_name="${3:-}"
  local script_body="${4:-exit 0}"

  local dir="${SANDBOX_DIR}/${base_dir}/${name}"
  mkdir -p "${dir}"

  if [[ -n "${script_name}" ]]; then
    cat > "${dir}/${script_name}" <<SCRIPT_EOF
#!/usr/bin/env bash
${script_body}
SCRIPT_EOF
    chmod +x "${dir}/${script_name}"
  fi
}

# Create a module with an init script that echoes received args.
_add_init_module() {
  local base_dir="$1"
  local name="$2"
  _add_module "${base_dir}" "${name}" "init.sh" 'echo "args: $*"'
}

# ── _run_module_script ─────────────────────────────────────────────────────

@test "runs script in each module that has it" {
  _source_lib
  _add_module "src/tools" "alpha" "install.sh" 'echo "alpha_ok"'
  _add_module "src/tools" "beta"  "install.sh" 'echo "beta_ok"'

  run _run_module_script "${SANDBOX_DIR}/src/tools" "install.sh" "Installing" "installed"
  assert_success
  assert_output --partial "alpha_ok"
  assert_output --partial "beta_ok"
}

@test "skips disabled modules" {
  _source_lib
  export MOCK_DISABLED_MODULES='["skip-me"]'
  _add_module "src/tools" "skip-me"  "install.sh" 'echo "should_not_run"'
  _add_module "src/tools" "keep-me"  "install.sh" 'echo "keep_ok"'

  run _run_module_script "${SANDBOX_DIR}/src/tools" "install.sh" "Installing" "installed"
  assert_success
  refute_output --partial "should_not_run"
  assert_output --partial "keep_ok"
  assert_output --partial "skip-me: disabled per config"
}

@test "warns when a disabled module still has configuration that it consumes" {
  _source_lib
  export MOCK_DISABLED_MODULES='["aws"]'
  cat > "${SANDBOX_DIR}/.devbot.global.jsonc" <<'EOF'
{ "aws_connections": { "prod": { "region": "eu-central-1" } } }
EOF
  _add_module "src/agentic" "aws"

  run _run_module_script "${SANDBOX_DIR}/src/agentic" "init.sh" "Initializing" "initialized"
  assert_success
  assert_output --partial "declares aws_connections"
  assert_output --partial "enable modules.aws"
}

@test "warns when the disabled kafka module still has a catalogue" {
  _source_lib
  export MOCK_DISABLED_MODULES='["kafka"]'
  cat > "${SANDBOX_DIR}/.devbot.global.jsonc" <<'EOF'
{ "kafka_connections": { "staging": { "bootstrap_servers": "broker:9092" } } }
EOF
  _add_module "src/agentic" "kafka"

  run _run_module_script "${SANDBOX_DIR}/src/agentic" "init.sh" "Initializing" "initialized"
  assert_success
  assert_output --partial "declares kafka_connections"
  assert_output --partial "enable modules.kafka"
}

@test "does not warn when a disabled module's configuration is empty" {  _source_lib
  export MOCK_DISABLED_MODULES='["aws"]'
  echo '{ "aws_connections": {} }' > "${SANDBOX_DIR}/.devbot.global.jsonc"
  _add_module "src/agentic" "aws"

  run _run_module_script "${SANDBOX_DIR}/src/agentic" "init.sh" "Initializing" "initialized"
  assert_success
  refute_output --partial "declares aws_connections"
}

@test "does not warn when a disabled module's configuration is null" {
  _source_lib
  export MOCK_DISABLED_MODULES='["aws"]'
  echo '{ "aws_connections": null }' > "${SANDBOX_DIR}/.devbot.global.jsonc"
  _add_module "src/agentic" "aws"

  run _run_module_script "${SANDBOX_DIR}/src/agentic" "init.sh" "Initializing" "initialized"
  assert_success
  refute_output --partial "declares aws_connections"
}

@test "skips modules without the script" {
  _source_lib
  _add_module "src/tools" "has-script"    "install.sh" 'echo "has_ok"'
  _add_module "src/tools" "no-script"     ""  # no install.sh

  run _run_module_script "${SANDBOX_DIR}/src/tools" "install.sh" "Installing" "installed"
  assert_success
  assert_output --partial "has_ok"
  refute_output --partial "no-script"
}

@test "passes extra args to each script" {
  _source_lib
  _add_init_module "src/tools" "mod-a"

  run _run_module_script "${SANDBOX_DIR}/src/tools" "init.sh" "Initializing" "initialized" "/fake/project"
  assert_success
  assert_output --partial "args: /fake/project"
}

@test "handles script failure gracefully and continues" {
  _source_lib
  _add_module "src/tools" "failer"  "install.sh" 'echo "failer_ran"; exit 1'
  _add_module "src/tools" "survivor" "install.sh" 'echo "survivor_ok"'

  run _run_module_script "${SANDBOX_DIR}/src/tools" "install.sh" "Installing" "installed"
  assert_success
  assert_output --partial "failer_ran"
  assert_output --partial "survivor_ok"
  assert_output --partial "failed"
}

@test "exports MODULE_SCRIPT_COUNT for successful runs" {
  _source_lib
  _add_module "src/tools" "a" "install.sh"
  _add_module "src/tools" "b" "install.sh"

  _run_module_script "${SANDBOX_DIR}/src/tools" "install.sh" "Installing" "installed" >/dev/null
  [ "${MODULE_SCRIPT_COUNT}" = "2" ]
}

@test "exports MODULE_SCRIPT_FAILED for failures" {
  _source_lib
  _add_module "src/tools" "a" "install.sh" 'exit 1'

  _run_module_script "${SANDBOX_DIR}/src/tools" "install.sh" "Installing" "installed" >/dev/null
  [ "${MODULE_SCRIPT_FAILED}" = "1" ]
  [ "${MODULE_SCRIPT_COUNT}" = "0" ]
}

@test "reports ok when no scripts found" {
  _source_lib
  # base dir with no subdirectories at all
  mkdir -p "${SANDBOX_DIR}/src/tools/empty-dir"

  run _run_module_script "${SANDBOX_DIR}/src/tools" "install.sh" "Installing" "installed"
  assert_success
  assert_output --partial "No install.sh scripts found"
}

@test "_run_service_scripts publishes the same counts _run_module_script does" {
  # Callers of the multi-base-dir variant (bin/up.sh and its up stamp) need the
  # failure count without parsing output — the contract must not drift.
  _source_lib
  _add_module "src/tools" "ok" "up.sh"
  _add_module "src/tools" "bad" "up.sh" 'exit 1'

  _run_service_scripts "up.sh" "${SANDBOX_DIR}" >/dev/null
  [ "${MODULE_SCRIPT_COUNT}" = "1" ]
  [ "${MODULE_SCRIPT_FAILED}" = "1" ]
}

@test "works with agentic modules path" {
  _source_lib
  _add_module "src/agentic" "mod-x" "update.sh" 'echo "agentic_ok"'

  run _run_module_script "${SANDBOX_DIR}/src/agentic" "update.sh" "Updating" "updated"
  assert_success
  assert_output --partial "agentic_ok"
}

# ── Wrapper: _install_modules ──────────────────────────────────────────────

@test "_install_modules calls install.sh with correct labels" {
  _source_lib
  _add_module "src/tools" "pkg" "install.sh" 'echo "installed"'

  run _install_modules "${SANDBOX_DIR}/src/tools"
  assert_success
  assert_output --partial "Installing pkg"
  assert_output --partial "pkg installed"
}

# ── Wrapper: _update_modules ───────────────────────────────────────────────

@test "_update_modules calls update.sh with correct labels" {
  _source_lib
  _add_module "src/tools" "pkg" "update.sh" 'echo "updated"'

  run _update_modules "${SANDBOX_DIR}/src/tools"
  assert_success
  assert_output --partial "Updating pkg"
  assert_output --partial "pkg updated"
}

# ── Wrapper: _init_modules ─────────────────────────────────────────────────

@test "_init_modules passes extra args through" {
  _source_lib
  _add_init_module "src/tools" "pkg"

  run _init_modules "${SANDBOX_DIR}/src/tools" "/my/project"
  assert_success
  assert_output --partial "Initializing pkg"
  assert_output --partial "args: /my/project"
}

# ── Wrapper: _uninstall_modules ────────────────────────────────────────────

@test "_uninstall_modules calls uninstall.sh with correct labels" {
  _source_lib
  _add_module "src/tools" "pkg" "uninstall.sh" 'echo "uninstalled"'

  run _uninstall_modules "${SANDBOX_DIR}/src/tools"
  assert_success
  assert_output --partial "Uninstalling pkg"
  assert_output --partial "pkg uninstalled"
}

# ── Machine-wide runners: --all (install/update/uninstall) ──────────────────
# install/update/uninstall are machine-wide, so a module disabled per project
# must still be provisioned — the wrappers pass --all, exactly like
# _run_service_scripts --all does for down.sh.

@test "_run_module_script --all runs disabled modules' scripts too" {
  _source_lib
  export MOCK_DISABLED_MODULES='["skip-me"]'
  _add_module "src/tools" "skip-me" "install.sh" 'echo "skip_me_ran"'
  _add_module "src/tools" "keep-me" "install.sh" 'echo "keep_me_ran"'

  run _run_module_script --all "${SANDBOX_DIR}/src/tools" "install.sh" "Installing" "installed"
  assert_success
  assert_output --partial "skip_me_ran"
  assert_output --partial "keep_me_ran"
}

@test "_run_module_script --all passes remaining args through" {
  _source_lib
  export MOCK_DISABLED_MODULES='[]'
  _add_module "src/tools" "mod-a" "init.sh" 'echo "args: $*"'

  run _run_module_script --all "${SANDBOX_DIR}/src/tools" "init.sh" "Initializing" "initialized" "/my/project"
  assert_success
  assert_output --partial "args: /my/project"
}

@test "_install_modules runs disabled modules (machine-wide provisioning)" {
  _source_lib
  export MOCK_DISABLED_MODULES='["skip-me"]'
  _add_module "src/tools" "skip-me" "install.sh" 'echo "installed_skip_me"'

  run _install_modules "${SANDBOX_DIR}/src/tools"
  assert_success
  assert_output --partial "installed_skip_me"
}

@test "_update_modules runs disabled modules" {
  _source_lib
  export MOCK_DISABLED_MODULES='["skip-me"]'
  _add_module "src/tools" "skip-me" "update.sh" 'echo "updated_skip_me"'

  run _update_modules "${SANDBOX_DIR}/src/tools"
  assert_success
  assert_output --partial "updated_skip_me"
}

@test "_uninstall_modules runs disabled modules" {
  _source_lib
  export MOCK_DISABLED_MODULES='["skip-me"]'
  _add_module "src/tools" "skip-me" "uninstall.sh" 'echo "uninstalled_skip_me"'

  run _uninstall_modules "${SANDBOX_DIR}/src/tools"
  assert_success
  assert_output --partial "uninstalled_skip_me"
}

@test "_init_modules still skips disabled modules (per-project gate)" {
  _source_lib
  export MOCK_DISABLED_MODULES='["skip-me"]'
  _add_module "src/tools" "skip-me" "init.sh" 'echo "should_not_run"'
  _add_module "src/tools" "keep-me" "init.sh" 'echo "keep_ok"'

  run _init_modules "${SANDBOX_DIR}/src/tools" "/my/project"
  assert_success
  refute_output --partial "should_not_run"
  assert_output --partial "keep_ok"
  assert_output --partial "skip-me: disabled per config"
}

# ── _run_module_prereqs ────────────────────────────────────────────────────

@test "_run_module_prereqs runs every module's pre.sh, including disabled" {
  _source_lib
  command -v jq &>/dev/null || skip "jq not installed"
  export MOCK_DISABLED_MODULES='["skip-me"]'
  _add_module "src/agentic" "skip-me" "pre.sh" 'echo "skip_me_pre_ran"'
  _add_module "src/agentic" "keep-me" "pre.sh" 'echo "keep_me_pre_ran"'

  run _run_module_prereqs
  assert_success
  assert_output --partial "skip_me_pre_ran"
  assert_output --partial "keep_me_pre_ran"
}

# ── _collect_module_scripts ────────────────────────────────────────────────

@test "collects executable scripts from multiple base dirs" {
  _source_lib
  _add_module "src/tools"   "tool-a" "reset.sh" 'echo "a"'
  _add_module "src/agentic" "mod-b"  "reset.sh" 'echo "b"'

  run _collect_module_scripts "reset.sh" \
    "${SANDBOX_DIR}/src/tools" \
    "${SANDBOX_DIR}/src/agentic"

  assert_success
  assert_output --partial "/tool-a/"
  assert_output --partial "/mod-b/"
  # Exactly 2 lines
  [ "$(echo "${output}" | wc -l)" = "2" ]
}

@test "skips non-executable files" {
  _source_lib
  _add_module "src/tools" "mod-a" "reset.sh"
  # Make it non-executable
  chmod -x "${SANDBOX_DIR}/src/tools/mod-a/reset.sh"

  run _collect_module_scripts "reset.sh" "${SANDBOX_DIR}/src/tools"
  assert_success
  [ -z "${output}" ]
}

@test "returns empty when no matching scripts" {
  _source_lib
  mkdir -p "${SANDBOX_DIR}/src/tools/empty"

  run _collect_module_scripts "reset.sh" "${SANDBOX_DIR}/src/tools"
  assert_success
  [ -z "${output}" ]
}

# ── _run_service_scripts ───────────────────────────────────────────────────

@test "_run_service_scripts skips disabled modules without --all" {
  # Contrast case for --all: the default is still the per-project filter.
  _source_lib
  export MOCK_DISABLED_MODULES='["skip-me"]'
  _add_module "src/tools" "skip-me" "down.sh" 'echo "skip_me_ran"'
  _add_module "src/tools" "keep-me" "down.sh" 'echo "keep_me_ran"'

  run _run_service_scripts "down.sh" "/fake/project"
  assert_success
  refute_output --partial "skip_me_ran"
  assert_output --partial "keep_me_ran"
}

@test "_run_service_scripts --all runs disabled modules' scripts too" {
  # Machine-wide teardown needs this: a module disabled in this project may
  # still own a container the selected compose set does not declare.
  _source_lib
  export MOCK_DISABLED_MODULES='["skip-me"]'
  _add_module "src/tools" "skip-me" "down.sh" 'echo "skip_me_ran"'
  _add_module "src/tools" "keep-me" "down.sh" 'echo "keep_me_ran"'

  run _run_service_scripts --all "down.sh" "/fake/project"
  assert_success
  assert_output --partial "skip_me_ran"
  assert_output --partial "keep_me_ran"
}

@test "_run_service_scripts warns with the exit code when a module script fails" {
  # `devbot up` is the only diagnosis the user gets for a module that failed
  # mid-boot: a dim "had issues" skip reads as a tolerated no-op.
  _source_lib
  export MOCK_DISABLED_MODULES='[]'
  _add_module "src/tools" "failer" "up.sh" 'echo "failer_ran"; exit 2'
  _add_module "src/tools" "survivor" "up.sh" 'echo "survivor_ok"'

  run _run_service_scripts "up.sh" "/fake/project"

  # One broken module must not block the rest: the runner still returns 0.
  assert_success
  assert_output --partial "failer_ran"
  assert_output --partial "survivor_ok"
  assert_output --partial "FAILED (exit 2)"
  # ... but the phase summary must not read as unqualified success.
  assert_output --partial "1 up.sh script(s) completed, 1 FAILED"
}

@test "_run_service_scripts never hands its locker fds to a module script" {
  # A module up.sh may detach a long-lived child (graphify's cache prune). An
  # inherited flock fd would keep the caller's up lock held for that child's
  # whole lifetime, stalling the next start. down.sh holds a second one on 201.
  _add_module "src/tools" "probe" "up.sh" \
    'for fd in 200 201; do python3 -c "import os; os.fstat($fd)" 2>/dev/null && echo "fd$fd=open" || echo "fd$fd=closed"; done'

  run bash -c '
    source "'"${PROJECT_ROOT}"'/src/_shared/functions.sh"
    _devbot_get_disabled_modules() { echo "[]"; }
    exec 200>"'"${SANDBOX_DIR}"'/caller.lock"
    flock -x 200 2>/dev/null || true
    exec 201>"'"${SANDBOX_DIR}"'/caller-201.lock"
    flock -x 201 2>/dev/null || true
    _run_service_scripts "up.sh" "/fake/project"
    python3 -c "import os; os.fstat(200)" 2>/dev/null && echo "parent200=held"
    python3 -c "import os; os.fstat(201)" 2>/dev/null && echo "parent201=held"
  '

  assert_success
  assert_output --partial "fd200=closed"
  assert_output --partial "fd201=closed"
  assert_output --partial "parent200=held"
  assert_output --partial "parent201=held"
}

@test "_run_service_scripts --all passes remaining args through" {
  _source_lib
  export MOCK_DISABLED_MODULES='[]'
  _add_module "src/tools" "mod-a" "down.sh" 'echo "args: $*"'

  run _run_service_scripts --all "down.sh" "/my/project"
  assert_success
  assert_output --partial "args: /my/project"
}

@test "_run_service_scripts --shared selects with the union over every project" {
  # The machine phase runs for the SHARED stack, so its module set is the union
  # over every registered project — the same rule the compose scan applies. The
  # invoking project's own set must not narrow it.
  _source_lib
  export MOCK_DISABLED_MODULES='[]'
  _devbot_get_shared_disabled_modules() { echo '["skip-me"]'; }
  _add_module "src/tools" "skip-me" "up-shared.sh" 'echo "skip_me_ran"'
  _add_module "src/tools" "keep-me" "up-shared.sh" 'echo "keep_me_ran"'

  run _run_service_scripts --shared "up-shared.sh" "/fake/project"

  assert_success
  refute_output --partial "skip_me_ran"
  assert_output --partial "keep_me_ran"
}

@test "_run_service_scripts --shared does not forward its flag to the script" {
  _source_lib
  export MOCK_DISABLED_MODULES='[]'
  _add_module "src/tools" "probe" "up-shared.sh" 'echo "args: $*"'

  run _run_service_scripts --shared "up-shared.sh" "/my/project"

  assert_success
  assert_output --partial "args: /my/project"
  refute_output --partial "--shared"
}
