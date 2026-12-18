#!/usr/bin/env bats

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../../.." && pwd)"

  # `devbot init` registers the project in the global config; point it at a
  # throwaway copy so the developer's real .devbot.global.jsonc is untouched.
  # The file is gitignored and install-generated, so a checkout built before
  # `create` copied it may have none — the dist fallback keeps this runnable.
  GLOBAL_CONFIG="$(mktemp "${TMPDIR:-/tmp}/devbot-global.XXXXXX")"
  if [[ -f "${PROJECT_ROOT}/.devbot.global.jsonc" ]]; then
    cp "${PROJECT_ROOT}/.devbot.global.jsonc" "${GLOBAL_CONFIG}"
  else
    # The runtime config is gitignored; seed the dist CI copies, so the module
    # set under test is the one CI runs rather than a hand-written subset.
    cp "${PROJECT_ROOT}/.devbot.global.dist.jsonc" "${GLOBAL_CONFIG}"
  fi
  _pin_harness "${GLOBAL_CONFIG}"

  export DEV_BOT_GLOBAL_CONFIG="${GLOBAL_CONFIG}"

  # init self-heals missing memory-engine CLIs/models; keep this suite
  # hermetic by putting a no-op md-search on PATH so init never installs one
  # from the network or downloads the embedding model.
  STUB_BIN="$(mktemp -d)"
  cat > "${STUB_BIN}/md-search" <<'STUB'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "0.6.2"
fi
exit 0
STUB
  chmod +x "${STUB_BIN}/md-search"
  export PATH="${STUB_BIN}:${PATH}"
}

teardown() {
  rm -f "${GLOBAL_CONFIG:-}"
  rm -rf "${STUB_BIN:-}"
  unset DEV_BOT_GLOBAL_CONFIG
}

# The harness decides what init scaffolds. Pin the one these assertions
# describe, so the suite tests the opencode wiring whatever the developer's
# own config selects. The repo's own JSONC writer keeps the comments.
_pin_harness() {
  python3 "${PROJECT_ROOT}/src/_shared/set_jsonc_key.py" "$1" harness '"opencode"' >/dev/null
}

# `devbot init` skips a disabled module's init entirely, so a project with the
# graphify module disabled has no .graphifyignore even when the CLI is installed.
graphify_disabled() {
  bash -c "source '${PROJECT_ROOT}/src/_shared/functions.sh'; _devbot_get_disabled_modules '$1'" \
    | grep -q '"graphify"'
}

@test "the harness pin overrides whatever the global config selects" {
  # The assertions below describe the opencode scaffold. Inheriting the
  # developer's harness would test a different scaffold on their machine and
  # the opencode one only on CI.
  local f; f="$(mktemp "${TMPDIR:-/tmp}/devbot-harness.XXXXXX")"
  printf '{\n  "harness": "opencode-v2", // the developer chose this\n}\n' > "$f"

  _pin_harness "$f"

  grep -qE '"harness"[[:space:]]*:[[:space:]]*"opencode"' "$f" \
    || fail "the pin must rewrite the harness"
  grep -qF 'the developer chose this' "$f" || fail "the pin must keep the file's comments"
  rm -f "$f"
}

@test "devbot init scaffolds a project directory from the test template" {
  local test_project="$PROJECT_ROOT/storage/test"
  local template_dir="$TEST_DIR/_test-template"

  # Clean up any previous test run
  rm -rf "$test_project"
  mkdir -p "$(dirname "$test_project")"

  # Copy template to test location
  cp -r "$template_dir" "$test_project"

  # Run devbot init in the test project directory.
  # Note: cmd_init calls install.sh which has its own env dependencies (docker, ollama).
  # The scaffolding (steps 1-5) completes before install.sh runs (step 6),
  # so we verify scaffolding files directly rather than coupling to install.sh's exit code.
  run bash "$PROJECT_ROOT/bin/devbot" init "$test_project"
  # BW01: no exit-code assert — install.sh (step 6) may fail in envs missing ollama.
  # Test verifies scaffolding files directly. Warning is harmless.

  # ── Verify vault root ──────────────────────────────────────────────────
  [ -d "$test_project/.agents" ]

  # ── Verify bootstrap files ─────────────────────────────────────────────
  [ -f "$test_project/.agents/memory/active/ignore.md" ]
  [ ! -f "$test_project/.agents/memory/active/preemptive-skill-loading-list.md" ]
  [ ! -f "$test_project/.agents/memory/active/preemptive-skill-loading.md" ]
  [ -f "$test_project/.agents/memory/active/memory.md" ]

  # ── Verify latent subdirectories with .gitkeep ─────────────────────────
  [ -d "$test_project/.agents/memory/latent/ADRs" ]
  [ -f "$test_project/.agents/memory/latent/ADRs/.gitkeep" ]
  [ -d "$test_project/.agents/memory/latent/PDRs" ]
  [ -f "$test_project/.agents/memory/latent/PDRs/.gitkeep" ]
  [ -d "$test_project/.agents/memory/latent/learnings" ]
  [ -f "$test_project/.agents/memory/latent/learnings/.gitkeep" ]

  # ── Verify global symlink ──────────────────────────────────────────────
  [ -L "$test_project/.agents/memory/latent/global" ]
  [ "$(readlink "$test_project/.agents/memory/latent/global")" \
    = "$PROJECT_ROOT/storage/global-memories" ]

  # ── Verify work directories with .gitkeep ──────────────────────────────
  [ -d "$test_project/.agents/memory/work/todo" ]
  [ -f "$test_project/.agents/memory/work/todo/.gitkeep" ]
  [ -d "$test_project/.agents/memory/work/active" ]
  [ -f "$test_project/.agents/memory/work/active/.gitkeep" ]
  [ -d "$test_project/.agents/memory/work/archive" ]
  [ -f "$test_project/.agents/memory/work/archive/.gitkeep" ]

  # ── Verify reference and thinking with .gitkeep ────────────────────────
  [ -d "$test_project/.agents/memory/reference" ]
  [ -f "$test_project/.agents/memory/reference/.gitkeep" ]
  [ -d "$test_project/.agents/memory/thinking" ]
  [ -f "$test_project/.agents/memory/thinking/.gitkeep" ]

  # ── Verify config files ────────────────────────────────────────────────
  [ -f "$test_project/.devbot.project.jsonc" ]
  [ -f "$test_project/opencode.jsonc" ]
  grep -qF '"plugin"' "$test_project/opencode.jsonc" || fail "opencode.jsonc missing plugin key"
  grep -qF '"agent"' "$test_project/opencode.jsonc" || fail "opencode.jsonc missing agent key"
  grep -qF '"permission"' "$test_project/opencode.jsonc" || fail "opencode.jsonc missing permission key"

  # ── Verify config-change baseline written by init's final step ─────────
  # init.sh records a combined content hash of the global + project configs
  # (into <project>/.devbot.project.sha) so the next bare `devbot` start can
  # detect a config edit and auto-reinit. A fresh init must leave the baseline
  # present and matching the current content (otherwise the first start would
  # reinit spuriously).
  [ -f "$test_project/.devbot.project.sha" ] \
    || fail ".devbot.project.sha baseline not written by init"
  local expected_project_sha
  expected_project_sha="$(
    python3 - "$GLOBAL_CONFIG" "$test_project/.devbot.project.jsonc" <<'PY'
import hashlib
import sys

h = hashlib.sha256()
for i, path in enumerate(sys.argv[1:]):
    if i:
        h.update(b"\0")
    h.update(open(path, "rb").read())
print(h.hexdigest())
PY
  )"
  [ "$(<"$test_project/.devbot.project.sha")" = "$expected_project_sha" ] \
    || fail ".devbot.project.sha does not match the combined config content"
  # The retired global baseline must not be written.
  [ ! -e "$PROJECT_ROOT/.devbot.global.sha" ] \
    || fail ".devbot.global.sha should no longer be written by init"

  # ── Verify the repo's exclude was updated with the .ai/ entry ──────────
  # The scaffold lives inside this repo, so the exclude git reads is the
  # enclosing repository's — not a fabricated <project>/.git/info.
  local exclude
  exclude="$(bash -c "source '${PROJECT_ROOT}/src/_shared/functions.sh'; _devbot_git_exclude_path '${test_project}'")"
  [ -f "$exclude" ]
  grep -qF "# >>> DEVBOT - memory" "$exclude"
  # Generated runtime MCP manifests land in <devbot_dir>/mcp-runtime on every
  # init, so the project ignore block must cover them.
  grep -qF "# >>> DEVBOT" "$exclude"
  grep -qF "mcp-runtime" "$exclude"
  # Session locks the plugins create on demand.
  grep -qF "locks" "$exclude"
  # The record of what dev-bot wrote into opencode.jsonc, rewritten on every
  # init: it is dev-bot's state, not project state to commit.
  grep -qF ".opencode/.devbot-managed-mcps" "$exclude"

  # ── Verify .opencode directory created by opencode init ────────────────
  [ -d "$test_project/.opencode" ]
  [ -d "$test_project/.opencode/agents" ]
  [ -d "$test_project/.opencode/commands" ]
  [ -d "$test_project/.opencode/plugins" ]
  [ -d "$test_project/.opencode/tools" ]

  # Resolve the effective disabled set (modules map + codebase_index_provider
  # auto-disable) the same way init does, once, for every assertion below: a
  # disabled module links nothing, so each of them must skip it rather than
  # report its absent links as a defect.
  # The resolver converts its own failure into `[]` (… || echo "[]"), so its exit
  # status is always 0 and a status check cannot detect anything. Its dependency
  # is what can be checked: without python3 it yields `[]`, every module looks
  # enabled, and the assertions below would blame a link for the resolver.
  command -v python3 >/dev/null 2>&1 \
    || fail "python3 is required to resolve the disabled-module set"
  local disabled_names=""
  disabled_names="$(
    DEV_BOT_ROOT="${PROJECT_ROOT}" bash -c '
      source "${DEV_BOT_ROOT}/src/_shared/functions.sh"
      _devbot_get_disabled_modules "${1}" 2>/dev/null
    ' _ "${test_project}" 2>/dev/null
  )"
  module_disabled() { echo "${disabled_names}" | grep -qF "\"${1}\""; }

  # ── Verify agents match source ─────────────────────────────────────────
  # One link per agent, NAMED after its frontmatter name. An OpenCode 2 host
  # derives an agent id from the path below .opencode/agents, so a
  # module-directory link registers `devbot/devbot` and leaves the configured
  # bare `devbot` as a prompt-less agent with no persona.
  # Derived from the tree for the same reason as the commands below: a literal
  # list silently leaves any later module shipping agents unasserted.
  local -a source_agent_dirs=()
  local ad
  for ad in "$PROJECT_ROOT"/src/agentic/*/agents "$PROJECT_ROOT"/src/tools/*/agents; do
    [ -d "$ad" ] || continue
    compgen -G "$ad/*.md" >/dev/null || continue
    source_agent_dirs+=("$ad")
  done
  [ "${#source_agent_dirs[@]}" -gt 0 ] || fail "no module ships agents — the glob is wrong"
  for source_agents in "${source_agent_dirs[@]}"; do
    local MODULE
    MODULE="$(basename "$(dirname "$source_agents")")"
    module_disabled "${MODULE}" && continue
    [ -e "$test_project/.agents/agents/${MODULE}" ] \
      && fail "agents/${MODULE} module-directory link should not exist"
    for agent_file in "$source_agents"/*.md; do
      [ -f "$agent_file" ] || continue
      local agent_name="$(
        sed -n 's/^name:[[:space:]]*//p' "$agent_file" | head -1 | tr -d '"'
      )"
      local linked_agent="$test_project/.agents/agents/${agent_name}.md"
      [ -L "$linked_agent" ] || fail "agents/${agent_name}.md is not a symlink"
      [ "$(readlink "$linked_agent")" = "$agent_file" ] \
        || fail "agents/${agent_name}.md points wrong target"
      [ -L "$test_project/.opencode/agents/${agent_name}.md" ] \
        || fail ".opencode/agents/${agent_name}.md is not visible through the delegation"
    done
  done

  # ── Verify commands match source ───────────────────────────────────────
  # Commands are linked individually under .opencode/commands/ NAMED after their
  # full frontmatter name (devbot:audit → devbot:audit.md), so both harnesses
  # register /devbot:audit — opencode joins path segments with `/`, claudecode
  # with `:`. The pre-colon devbot/ category dir must be gone.
  # Derived from the tree, never a literal: a hand-maintained list let modules
  # silently escape this assertion — one was added and never covered. Modules the
  # fixture disables are skipped, because init links nothing for them.
  local -a source_command_dirs=()
  local d cmd_mod
  for d in "$PROJECT_ROOT"/src/agentic/*/commands "$PROJECT_ROOT"/src/tools/*/commands; do
    [ -d "$d" ] || continue
    compgen -G "$d/*.md" >/dev/null || continue
    cmd_mod="$(basename "$(dirname "$d")")"
    module_disabled "${cmd_mod}" && continue
    source_command_dirs+=("$d")
  done
  [ "${#source_command_dirs[@]}" -gt 0 ] || fail "no module ships commands — the glob is wrong"

  local linked_commands_dir="$test_project/.opencode/commands"
  [ -d "$linked_commands_dir" ] || fail ".opencode/commands/ is missing"
  [ ! -e "$linked_commands_dir/devbot" ] \
    || fail "the pre-colon commands/devbot/ category dir should be gone"
  for source_commands in "${source_command_dirs[@]}"; do
    local MODULE
    MODULE="$(basename "$(dirname "$source_commands")")"
    [ -L "$linked_commands_dir/${MODULE}" ] \
      && fail "old per-module command symlink commands/${MODULE} should not exist"
    for cmd_file in "$source_commands"/*.md; do
      [ -f "$cmd_file" ] || continue
      local cmd_name
      cmd_name="$(sed -n 's/^name:[[:space:]]*//p' "$cmd_file" | head -1 | tr -d '"')"
      local linked="$linked_commands_dir/${cmd_name}.md"
      [ -L "$linked" ] || fail "commands/${cmd_name}.md is not a symlink"
      [ "$(readlink "$linked")" = "$cmd_file" ] || fail "commands/${cmd_name}.md points wrong target"
    done
  done

  # ── Verify skills match source ─────────────────────────────────────────
  local source_skills_dir="$PROJECT_ROOT/src/agentic"
  # Skills live in .agents/skills (not .opencode/skills — the opencode harness
  # skips the skills delegation since opencode loads .agents/skills directly).
  local linked_skills="$test_project/.agents/skills/devbot"
  [ -d "$linked_skills" ] || fail "skills/devbot/ is missing"
  # Build expected module list: modules that have a skills/ directory and are
  # not in the effective disabled set.
  local expected_skills=""
  for mod_dir in "$source_skills_dir/"*/; do
    [[ -d "${mod_dir}skills" ]] || continue
    local mod_name=$(basename "$mod_dir")
    module_disabled "${mod_name}" && continue
    expected_skills="$expected_skills$mod_name\n"
  done
  # Compare against what's actually linked. The farm is one DIRECTORY per
  # module holding one link per skill, each named after the skill's frontmatter
  # name (the id an OpenCode 2 host resolves from the SKILL.md parent directory,
  # which is why `devbot:<skill>` and not the bare directory name is the link
  # name — audit-01 FAIL-4). A module counts as linked when it has at least one
  # such link.
  local actual_skills=""
  local module_dir
  for module_dir in "$linked_skills/"*/; do
    [[ -d "$module_dir" ]] || continue
    local has_skill=false
    local entry
    for entry in "$module_dir"*; do
      if [[ -L "$entry" && -f "$entry/SKILL.md" ]]; then
        has_skill=true
        break
      fi
    done
    [[ "$has_skill" == true ]] || continue
    actual_skills="$actual_skills$(basename "$module_dir")\n"
  done
  # The lists are printed on failure: this assertion has been seen to fail
  # intermittently in a full-suite run (never in isolation) with `actual`
  # empty, and the cause was not reproducible from the diff alone.
  if ! diff <(printf "$expected_skills" | sort) <(printf "$actual_skills" | sort); then
    fail "skills mismatch between source and per-skill links
      disabled: [$(printf '%s' "${disabled_names}" | tr '\n' ' ')]
      expected: [$(printf "$expected_skills" | tr '\n' ' ')]
      actual:   [$(printf "$actual_skills" | tr '\n' ' ')]"
  fi

  # ── Verify external module symlinks (from devbot root config) ────────────
  # addyosmani module configured in .devbot.jsonc should be cloned and wired.
  # This only applies when running from the real devbot install (not CI without vendor).
  # External artifacts wire into the DEVBOT DIR (.agents/<type>/<name>), not
  # .opencode/ — harness-agnostic (commit 75dd8883). Skills are never delegated
  # to .opencode/skills (the opencode harness loads .agents/skills directly), so
  # .agents/ is the authoritative location to assert.
  if [[ -d "$PROJECT_ROOT/vendor/addyosmani/agent-skills" ]]; then
    # agents symlink
    local addy_agents="$test_project/.agents/agents/addyosmani"
    [ -L "$addy_agents" ] || fail "agents/addyosmani is not a symlink"
    [ "$(readlink "$addy_agents")" = "$PROJECT_ROOT/vendor/addyosmani/agent-skills/agents" ] \
      || fail "agents/addyosmani points wrong target"
    [ -d "$(readlink "$addy_agents")" ] || fail "agents/addyosmani target missing"

    # skills symlink
    local addy_skills="$test_project/.agents/skills/addyosmani"
    [ -L "$addy_skills" ] || fail "skills/addyosmani is not a symlink"
    [ "$(readlink "$addy_skills")" = "$PROJECT_ROOT/vendor/addyosmani/agent-skills/skills" ] \
      || fail "skills/addyosmani points wrong target"
    [ -d "$(readlink "$addy_skills")" ] || fail "skills/addyosmani target missing"
  fi

  # ── Verify plugins are symlinked and trigger correct tools ──────────────
  # Convention: plugin files named on-<event>-<module>.<ext> in hooks/opencode/
  # should have corresponding tool files in the module's tools/ directory.
  # Verify by checking the symlink target resolves to a real hook file,
  # and that the same module has at least one tool in .opencode/tools/.
  for plugin in "$test_project/.opencode/plugins/"*; do
    [ -f "$plugin" ] || continue
    # graphify.js is installed as a regular file by `graphify install --platform opencode --project`
    # (external tool), so skip it — the other plugins are symlinked from module hooks/opencode/
    [[ "$(basename "$plugin")" == "graphify.js" ]] && continue
    # Should be a symlink to a real hook file
    [ -L "$plugin" ] || fail "Plugin $plugin is not a symlink"
    [ -e "$plugin" ] || fail "Plugin $plugin symlink is broken (target: $(readlink "$plugin"))"
  done

  # Specific checks for key plugins — the generic adapter and the manifest-
  # declared auto-recover hooks (loaded via on-hooks, not standalone).
  grep -qF "hooks.json" "$test_project/.opencode/plugins/on-hooks.ts" \
    || fail "generic on-hooks adapter missing"

  grep -qF "auto-recover" "$PROJECT_ROOT/src/agentic/auto-recover/hooks.json" \
    || fail "auto-recover manifest missing"
  grep -qF "watchdog-silent-stall" "$PROJECT_ROOT/src/agentic/auto-recover/hooks.json" \
    || fail "watchdog manifest missing"

  # Manifest-declared hooks must not be registered standalone (double-fire).
  [ ! -e "$test_project/.opencode/plugins/on-session_error-auto-recover.ts" ] \
    || fail "auto-recover hook double-registered as standalone plugin"
  [ ! -e "$test_project/.opencode/plugins/on-watchdog-silent-stall.ts" ] \
    || fail "watchdog hook double-registered as standalone plugin"

  # ── Verify module files created by init scripts ────────────────────────
  # graphify's init exits before wiring .graphifyignore when the CLI is not
  # installed, and never runs at all when the module is disabled for the
  # project — either way the file is legitimately absent.
  if command -v graphify >/dev/null 2>&1 && ! graphify_disabled "$test_project"; then
    [ -f "$test_project/.graphifyignore" ]
  fi
  [ -f "$test_project/repomix.config.json" ]

  # ── Verify git hooks created by graphify (optional, requires graphify binary) ──
  if [ -f "$test_project/.git/hooks/post-checkout" ]; then
    [ -f "$test_project/.git/hooks/post-checkout" ]
    grep -qF "DEVBOT GRAPHIFY" "$test_project/.git/hooks/post-checkout"
    [ -f "$test_project/.git/hooks/post-merge" ]
    grep -qF "DEVBOT GRAPHIFY" "$test_project/.git/hooks/post-merge"
    [ -f "$test_project/.git/hooks/post-rewrite" ]
    grep -qF "DEVBOT GRAPHIFY" "$test_project/.git/hooks/post-rewrite"

    # ── Verify git hooks created by remember-session + graphify ────────────
    [ -f "$test_project/.git/hooks/post-commit" ]
    grep -qF "DEVBOT GRAPHIFY" "$test_project/.git/hooks/post-commit"
    grep -qF "DEVBOT remember-session START" "$test_project/.git/hooks/post-commit"
  fi
  # ── Cleanup ────────────────────────────────────────────────────────────
#  rm -rf "$test_project"
}


@test "devbot help labels install root and prints the current project" {
  # audit-51 §6 NOTE: "Project root" used to print the CLI's install location,
  # which a user inside a project read as scoping. Inside a project (cwd has
  # .devbot.project.jsonc) help must show both Project and Install root.
  local scratch
  scratch="$(mktemp -d)"
  echo '{"project_name": "scratch-proj"}' > "$scratch/.devbot.project.jsonc"

  cd "$scratch"
  run bash "$PROJECT_ROOT/bin/devbot" help
  cd "$PROJECT_ROOT"

  assert_success
  # Labels carry ANSI colour escapes between label and value — assert each part
  # separately.
  assert_output --partial "Project:"
  assert_output --partial "$scratch"
  assert_output --partial "Install root:"
  assert_output --partial "$PROJECT_ROOT"
  refute_output --partial "Project root:"

  rm -r "$scratch"
}

@test "devbot help outside a project omits the Project line" {
  local scratch
  scratch="$(mktemp -d)"

  cd "$scratch"
  run bash "$PROJECT_ROOT/bin/devbot" help
  cd "$PROJECT_ROOT"

  assert_success
  assert_output --partial "Install root:"
  assert_output --partial "$PROJECT_ROOT"
  refute_output --partial "Project:"
  refute_output --partial "Project root:"

  rm -r "$scratch"
}


@test "devbot list commands includes src/tools commands (audit-53 FAIL-2)" {
  # audit.md / audit-fix.md live in src/tools/devbot-cli/commands/ — the old
  # agentic-only glob omitted them from `devbot list commands` even though they
  # were wired and functional.
  run bash "$PROJECT_ROOT/bin/devbot" list commands
  assert_success
  assert_output --partial "devbot:audit"
  assert_output --partial "devbot:audit-fix"
  assert_output --partial "devbot-cli"
}

