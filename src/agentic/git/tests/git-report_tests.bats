#!/usr/bin/env bats
# =============================================================================
# src/agentic/git/tests/git-report_tests.bats
# Tests for the git-report bash entrypoint.
# Tests from the bash entrypoint, covering all options and outputs.
# =============================================================================

setup() {
  bats_require_minimum_version 1.5.0
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  TOOL="$MODULE_DIR/tools/git-report.mcp.sh"

  # Create a temporary git repo for testing
  REPO="$(mktemp -d)"
  git -C "$REPO" init --initial-branch=main &>/dev/null
  git -C "$REPO" config user.email "test@test.com"
  git -C "$REPO" config user.name "Test"
  # Hermetic: don't inherit the developer's global commit.gpgsign — signing
  # every test commit (gpg agent round-trip ~1.3s) makes the suite crawl.
  git -C "$REPO" config commit.gpgsign false
  echo "initial" > "$REPO/file.txt"
  git -C "$REPO" add -A && git -C "$REPO" commit -m "initial commit" &>/dev/null

  command -v python3 &>/dev/null || skip "python3 not installed"

  # A second repo, for --cwd: the tool must report the target, not the CWD.
  OTHER="$(mktemp -d)"
  git -C "$OTHER" init --initial-branch=feature &>/dev/null
  git -C "$OTHER" config user.email "test@test.com"
  git -C "$OTHER" config user.name "Test"
  git -C "$OTHER" config commit.gpgsign false
  echo "other" > "$OTHER/other.txt"
  git -C "$OTHER" add -A && git -C "$OTHER" commit -m "other repo commit" &>/dev/null
}

teardown() {
  rm -rf "$REPO" "$OTHER" 2>/dev/null || true
}

# Helper: run tool in the test repo directory
run_tool() {
  run bash -c "cd '$REPO' && bash '$TOOL' $*"
}

# ── Default (no args) ─────────────────────────────────────────────────────────

@test "default: outputs Git Report header" {
  run_tool

  assert_success
  assert_line --index 0 "## Git Report"
}

@test "default: no origin remote reports current branch as default (audit-35 NOTE)" {
  # The setup repo has no `origin` remote at all. The tool already runs
  # `git remote set-head origin --auto` internally (best-effort) and it cannot
  # succeed without an origin — so the remote line must say "no remote
  # configured", not suggest a command that was already tried and will fail
  # again (audit-19 incidental NOTE). With no remote, the only meaningful
  # "default branch" is the current one (HEAD): report it instead of a bare
  # "(unknown)" so the report stays useful on remote-less repos (audit-35 NOTE).
  run_tool

  assert_success
  assert_output --partial '**Default branch:** `main`'
  assert_output --partial "(unknown — no remote configured)"
  refute_output --partial "**Default branch:** \`(unknown)\`"
  refute_output --partial "git remote set-head origin --auto"
}

@test "default: no origin remote renders an up-to-date unique-commits section" {
  run_tool

  assert_success
  assert_output --partial "### Commits Unique to Current Branch"
  assert_output --partial "_(none — branch is up to date or default branch unknown)_"
}

@test "--cwd: reports the target repository, not the process CWD" {
  run_tool --cwd "$OTHER"

  assert_success
  assert_output --partial "**Repository:** \`$(cd "$OTHER" && pwd -P)\`"
  assert_output --partial "**Current branch:** \`feature\`"
  assert_output --partial "other repo commit"
}

@test "--cwd: a registered project name resolves to its path" {
  # The flag takes a directory or a registered project name, so a sibling
  # checkout is reachable from the MCP server's fixed cwd without `cd`.
  local cfg="$BATS_TEST_TMPDIR/global.jsonc"
  printf '{"projects": ["%s"]}\n' "$OTHER" >"$cfg"
  local name
  name="$(basename "$OTHER")"

  run bash -c "cd '$REPO' && DEV_BOT_GLOBAL_CONFIG='$cfg' bash '$TOOL' --cwd '$name'"

  assert_success
  assert_output --partial "**Repository:** \`$(cd "$OTHER" && pwd -P)\`"
  assert_output --partial "other repo commit"
}

@test "--cwd: an unknown project name is a usage error" {
  local cfg="$BATS_TEST_TMPDIR/global.jsonc"
  printf '{"projects": []}\n' >"$cfg"

  run -2 bash -c "cd '$REPO' && DEV_BOT_GLOBAL_CONFIG='$cfg' bash '$TOOL' --cwd 'nosuchproject'"

  assert_output --partial "no registered project name"
}

@test "--cwd: a missing directory is an error" {
  run -2 bash -c "cd '$REPO' && bash '$TOOL' --cwd /nonexistent/repo"

  assert_output --partial "ERROR: --cwd is not a directory"
}

@test "--cwd: a directory outside git is an error" {
  local plain="$BATS_TEST_TMPDIR/plain"
  mkdir -p "$plain"

  run -2 bash -c "cd '$REPO' && bash '$TOOL' --cwd '$plain'"

  assert_output --partial "ERROR: --cwd is not a git repository"
}

@test "a positional repository is the same as --cwd" {
  # The obvious first call — `git-report <dir>` — used to die in argparse with
  # "unrecognized arguments", which reads as a broken tool (audit-03 N2).
  run_tool "$OTHER"

  assert_success
  assert_output --partial "**Repository:** \`$(cd "$OTHER" && pwd -P)\`"
  assert_output --partial "other repo commit"
}

@test "a positional repository that is missing is named as the positional" {
  # The error must name the spelling the caller used, not a flag they never wrote.
  run -2 bash -c "cd '$REPO' && bash '$TOOL' /nonexistent/repo"

  assert_output --partial "ERROR: positional path is not a directory"
}

@test "a positional repository and --cwd together are refused" {
  run -2 bash -c "cd '$REPO' && bash '$TOOL' --cwd '$OTHER' '$OTHER'"

  assert_output --partial "not both"
}

@test "default: shows current branch" {
  run_tool

  assert_success
  assert_output --partial "**Current branch:**"
}

@test "default: shows recent commits" {
  run_tool

  assert_success
  assert_output --partial "### Recent Commits"
}

@test "default: shows status section" {
  run_tool

  assert_success
  assert_output --partial "### Status"
}

@test "default: shows staged changes section" {
  run_tool

  assert_success
  assert_output --partial "### Staged Changes"
}

# ── --log-count flag ──────────────────────────────────────────────────────────

@test "--log-count 3: shows exactly 3 commits" {
  # Add 5 more commits
  for i in 1 2 3 4 5; do
    echo "change $i" >> "$REPO/file.txt"
    git -C "$REPO" add -A && git -C "$REPO" commit -m "commit $i" &>/dev/null
  done

  run_tool --log-count 3

  assert_success
  # Count bullet-point commit lines
  local count=0
  while IFS= read -r line; do
    if [[ "$line" == "- "* ]]; then
      count=$((count + 1))
    fi
  done <<< "$output"
  [[ "$count" -eq 3 ]]
}

@test "--log-count 0: shows no commits placeholder" {
  run_tool --log-count 0

  assert_success
  assert_output --partial "_(no commits)_"
}

# ── Working directory state ───────────────────────────────────────────────────

@test "dirty working tree: status reflects uncommitted changes" {
  echo "dirty" >> "$REPO/file.txt"
  git -C "$REPO" add file.txt

  run_tool

  assert_success
  assert_output --partial "Changes to be committed"
}

@test "clean working tree: status shows clean" {
  run_tool

  assert_success
  assert_output --partial "working tree clean"
}

# ── Staged changes ────────────────────────────────────────────────────────────

@test "staged changes: shows diff when something is staged" {
  echo "staged_content" > "$REPO/new_file.txt"
  git -C "$REPO" add new_file.txt

  run_tool

  assert_success
  assert_output --partial "### Staged Changes (summary)"
  assert_output --partial "new_file.txt"
}

@test "nothing staged: shows placeholder" {
  run_tool

  assert_success
  assert_output --partial "_(nothing staged)_"
}

# ── Output format ─────────────────────────────────────────────────────────────

@test "output: sections appear in correct order" {
  run_tool

  assert_success
  local header_lines=(
    "## Git Report"
    "### Recent Commits"
    "### Status"
    "### Staged Changes (summary)"
    "### Commits Unique to Current Branch"
    "### Index Integrity"
  )

  local last_idx=-1
  for header in "${header_lines[@]}"; do
    for i in "${!lines[@]}"; do
      if [[ "${lines[$i]}" == "$header" ]]; then
        [[ $i -gt $last_idx ]]
        last_idx=$i
        break
      fi
    done
  done
}

@test "output: uses code fences around status block" {
  run_tool

  assert_success
  assert_output --regexp '\`\`\`'
}

@test "output: no --json flag accepted (argparse error)" {
  run -2 bash -c "cd '$REPO' && bash '$TOOL' --json 2>&1"

  assert_output --partial "unrecognized arguments"
}

@test "output: --markdown flag not accepted" {
  run -2 bash -c "cd '$REPO' && bash '$TOOL' --markdown 2>&1"

  assert_output --partial "unrecognized arguments"
}

# ── Exit code guarantees ──────────────────────────────────────────────────────

@test "exit code 0 on success" {
  run_tool
  assert_success
}

@test "outside git repo: shows empty branch and no commits gracefully" {
  local tmpdir
  tmpdir="$(mktemp -d)"

  run bash -c "cd '$tmpdir' && bash '$TOOL' 2>&1"

  assert_success
  assert_line --index 0 "## Git Report"
  assert_output --partial "Current branch:** \`\`"
  assert_output --partial "_(no commits)_"

  rm -rf "$tmpdir"
}

@test "--commits reports one block per commit with its stat" {
    git -C "$REPO" checkout -q -b work
    echo "more" >>"$REPO/file.txt"
    git -C "$REPO" commit -q -am "second: change file"

    run bash "$TOOL" --commits "HEAD~1..HEAD" --cwd "$REPO"
    assert_success
    assert_output --partial '## Commits in `HEAD~1..HEAD`'
    assert_output --partial "second: change file"
    assert_output --partial "file.txt"
}

@test "--commits with an empty range says so instead of failing" {
    run bash "$TOOL" --commits "HEAD..HEAD" --cwd "$REPO"
    assert_success
    assert_output --partial "no commits in range"
}

@test "--commits --paths limits the stat to the given paths" {
    git -C "$REPO" checkout -q -b work2
    echo "a" >"$REPO/one.txt"
    echo "b" >"$REPO/two.txt"
    git -C "$REPO" add -A
    git -C "$REPO" commit -q -m "third: two files"

    run bash "$TOOL" --commits "HEAD~1..HEAD" --paths one.txt --cwd "$REPO"
    assert_success
    assert_output --partial "one.txt"
    refute_output --partial "two.txt"
}

@test "the snapshot surfaces unstaged changes and upstream divergence" {
    echo "dirty" >>"$REPO/file.txt"

    run bash "$TOOL" --cwd "$REPO"
    assert_success
    assert_output --partial "Unstaged Changes (summary)"
    assert_output --partial "file.txt"
    assert_output --partial "**Upstream:**"
}

@test "polyrepo: root report summarises the registered child repositories" {
  local poly="$BATS_TEST_TMPDIR/polyrepo"
  mkdir -p "$poly"
  git -C "$poly" init -q --initial-branch=main
  git -C "$poly" config user.email "test@test.com"
  git -C "$poly" config user.name "Test"
  git -C "$poly" config commit.gpgsign false
  printf '{"workspace": {"type": "polyrepo"}}\n' > "$poly/.devbot.project.jsonc"
  git -C "$poly" add -A && git -C "$poly" commit -q -m root

  local child="$BATS_TEST_TMPDIR/child-a"
  git clone -q "$REPO" "$child"
  git -C "$child" config user.email "test@test.com"
  git -C "$child" config user.name "Test"
  git -C "$child" config commit.gpgsign false
  echo "dirty" >> "$child/file.txt"

  local cfg="$BATS_TEST_TMPDIR/global.jsonc"
  printf '{"projects": ["%s", "%s", "%s"]}\n' "$REPO" "$child" "$poly" > "$cfg"

  run env DEV_BOT_GLOBAL_CONFIG="$cfg" bash "$TOOL" --cwd "$poly"

  assert_success
  assert_output --partial "### Child Repositories"
  assert_output --partial "**child-a**"
  assert_output --partial '`main`, 1 changed'
  assert_output --partial "child project(s)"
}

@test "repo: no child-repositories section outside a polyrepo" {
  run_tool

  assert_success
  refute_output --partial "### Child Repositories"
}

@test "polyrepo: an inherited workspace.type does not make a checkout a root" {
  local poly="$BATS_TEST_TMPDIR/poly-inherit"
  mkdir -p "$poly"
  git -C "$poly" init -q --initial-branch=main
  git -C "$poly" config user.email "test@test.com"
  git -C "$poly" config user.name "Test"
  git -C "$poly" config commit.gpgsign false
  printf '{"project_name": "poly"}\n' > "$poly/.devbot.project.jsonc"
  git -C "$poly" add -A && git -C "$poly" commit -q -m root

  local cfg="$BATS_TEST_TMPDIR/global-inherit.jsonc"
  printf '{"workspace": {"type": "polyrepo"}, "projects": ["%s", "%s"]}\n' "$REPO" "$poly" > "$cfg"

  run env DEV_BOT_GLOBAL_CONFIG="$cfg" bash "$TOOL" --cwd "$poly"

  assert_success
  refute_output --partial "### Child Repositories"
}

@test "polyrepo: a root with no registered children still reports the workspace" {
  local poly="$BATS_TEST_TMPDIR/poly-empty"
  mkdir -p "$poly"
  git -C "$poly" init -q --initial-branch=main
  git -C "$poly" config user.email "test@test.com"
  git -C "$poly" config user.name "Test"
  git -C "$poly" config commit.gpgsign false
  printf '{"workspace": {"type": "polyrepo"}}\n' > "$poly/.devbot.project.jsonc"
  git -C "$poly" add -A && git -C "$poly" commit -q -m root

  local cfg="$BATS_TEST_TMPDIR/global-empty.jsonc"
  printf '{"projects": ["%s"]}\n' "$poly" > "$cfg"

  run env DEV_BOT_GLOBAL_CONFIG="$cfg" bash "$TOOL" --cwd "$poly"

  assert_success
  assert_output --partial "### Child Repositories"
  assert_output --partial "_(no registered child projects)_"
}

@test "polyrepo: a child with no upstream renders no upstream" {
  local poly="$BATS_TEST_TMPDIR/poly-noup"
  mkdir -p "$poly"
  git -C "$poly" init -q --initial-branch=main
  git -C "$poly" config user.email "test@test.com"
  git -C "$poly" config user.name "Test"
  git -C "$poly" config commit.gpgsign false
  printf '{"workspace": {"type": "polyrepo"}}\n' > "$poly/.devbot.project.jsonc"
  git -C "$poly" add -A && git -C "$poly" commit -q -m root

  local child="$BATS_TEST_TMPDIR/child-noup"
  mkdir -p "$child"
  git -C "$child" init -q --initial-branch=main
  git -C "$child" config user.email "test@test.com"
  git -C "$child" config user.name "Test"
  git -C "$child" config commit.gpgsign false
  echo "x" > "$child/x.txt"
  git -C "$child" add -A && git -C "$child" commit -q -m child

  local cfg="$BATS_TEST_TMPDIR/global-noup.jsonc"
  printf '{"projects": ["%s", "%s"]}\n' "$child" "$poly" > "$cfg"

  run env DEV_BOT_GLOBAL_CONFIG="$cfg" bash "$TOOL" --cwd "$poly"

  assert_success
  assert_output --partial "no upstream"
}

@test "polyrepo: untracked files inside a new directory are counted individually" {
  local poly="$BATS_TEST_TMPDIR/poly-untracked"
  mkdir -p "$poly"
  git -C "$poly" init -q --initial-branch=main
  git -C "$poly" config user.email "test@test.com"
  git -C "$poly" config user.name "Test"
  git -C "$poly" config commit.gpgsign false
  printf '{"workspace": {"type": "polyrepo"}}\n' > "$poly/.devbot.project.jsonc"
  git -C "$poly" add -A && git -C "$poly" commit -q -m root

  local child="$BATS_TEST_TMPDIR/child-untracked"
  mkdir -p "$child/newdir"
  git -C "$child" init -q --initial-branch=main
  git -C "$child" config user.email "test@test.com"
  git -C "$child" config user.name "Test"
  git -C "$child" config commit.gpgsign false
  echo "a" > "$child/newdir/a.txt"
  echo "b" > "$child/newdir/b.txt"

  local cfg="$BATS_TEST_TMPDIR/global-untracked.jsonc"
  printf '{"projects": ["%s", "%s"]}\n' "$child" "$poly" > "$cfg"

  run env DEV_BOT_GLOBAL_CONFIG="$cfg" bash "$TOOL" --cwd "$poly"

  assert_success
  assert_output --partial "2 changed"
}
