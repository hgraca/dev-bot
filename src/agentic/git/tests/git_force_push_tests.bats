#!/usr/bin/env bats
# =============================================================================
# src/agentic/git/tests/git_force_push_tests.bats
# Guards the force-push contract: the config gate, the default-branch refusal
# (including one that is not main/master, and one read from the remote itself),
# the lease that keeps a bare `--force` from ever running, and the
# worktree-to-project config lookup.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  TOOL="$MODULE_DIR/tools/git-force-push.mcp.sh"

  command -v python3 >/dev/null || skip "python3 not installed"
  command -v git >/dev/null || skip "git not installed"

  TMP="$BATS_TEST_TMPDIR"
  ORIGIN="$TMP/origin.git"
  REPO="$TMP/repo"
  GLOBAL="$TMP/global.jsonc"
  printf '{}\n' >"$GLOBAL"
  export DEV_BOT_GLOBAL_CONFIG="$GLOBAL"

  git init -q --bare --initial-branch=main "$ORIGIN"

  SEED="$TMP/seed"
  git init -q --initial-branch=main "$SEED"
  _config "$SEED"
  git -C "$SEED" remote add origin "$ORIGIN"
  echo one >"$SEED/file.txt"
  git -C "$SEED" add -A
  git -C "$SEED" commit -q -m "initial"
  git -C "$SEED" push -q -u origin main

  # A clone, so refs/remotes/origin/HEAD exists and names main.
  git clone -q "$ORIGIN" "$REPO"
  _config "$REPO"

  git -C "$REPO" checkout -q -b feat/x
  echo work >"$REPO/x.txt"
  git -C "$REPO" add -A
  git -C "$REPO" commit -q -m "work"
  git -C "$REPO" push -q -u origin feat/x
}

teardown() {
  rm -rf "$TMP" 2>/dev/null || true
}

_config() {
  git -C "$1" config user.email "test@test.com"
  git -C "$1" config user.name "Test"
  git -C "$1" config commit.gpgsign false
}

# The project's switch, in the form a user writes it.
_allow() {
  printf '{ "workspace": { "allow_force_push": %s } }\n' "$1" >"$REPO/.devbot.project.jsonc"
}

# Rewrite the branch tip so the remote is no longer a fast-forward of it.
_rewrite() {
  git -C "$REPO" commit -q --amend -m "work (squashed)"
}

# The head the caller captured before rewriting — what the lease is pinned to.
_expect() {
  git -C "${1:-$REPO}" rev-parse --verify --quiet "origin/feat/x" 2>/dev/null || true
}

_remote_head() {
  git -C "$ORIGIN" rev-parse "refs/heads/$1"
}

@test "mcp-meta describes the gated force-push" {
  run bash "$TOOL" mcp-meta
  assert_success
  assert_output --partial '"name":"git-force-push"'
  assert_output --partial "allow_force_push"
}

@test "a true switch force-pushes the branch and the rewrite lands" {
  _allow true
  local remote_before
  remote_before="$(_remote_head feat/x)"
  _rewrite

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$remote_before"

  assert_success
  assert_equal "$(_remote_head feat/x)" "$(git -C "$REPO" rev-parse HEAD)"
  [ "$(_remote_head feat/x)" != "$remote_before" ]
}

@test "an absent switch refuses, and the remote stays where it was" {
  _rewrite
  local remote_before expect
  remote_before="$(_remote_head feat/x)"
  expect="$remote_before"

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$expect"

  assert_failure 3
  assert_output --partial "allow_force_push"
  assert_equal "$(_remote_head feat/x)" "$remote_before"
}

@test "an explicit false refuses" {
  _allow false

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$(_expect)"

  assert_failure 3
  assert_output --partial "allow_force_push"
}

@test "a project true beats a global false" {
  printf '{ "workspace": { "allow_force_push": false } }\n' >"$GLOBAL"
  _allow true
  _rewrite

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$(_expect)"

  assert_success
  assert_equal "$(_remote_head feat/x)" "$(git -C "$REPO" rev-parse HEAD)"
}

@test "a global true reaches a project that states nothing" {
  printf '{ "workspace": { "allow_force_push": true } }\n' >"$GLOBAL"
  _rewrite

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$(_expect)"

  assert_success
}

@test "the lease is required, so a bare force can never run" {
  _allow true
  _rewrite

  run bash "$TOOL" --cwd "$REPO" --branch feat/x

  assert_failure 2
  assert_output --partial "--expect"
}

@test "the default branch is refused even when the switch is on" {
  _allow true
  _rewrite

  run bash "$TOOL" --cwd "$REPO" --branch main --expect "$(_remote_head main)"

  assert_failure 4
  assert_output --partial "protected branch"
}

@test "main and master stay protected when the remote HEAD is unknown" {
  _allow true
  git -C "$REPO" update-ref -d refs/remotes/origin/HEAD
  git -C "$REPO" branch master feat/x

  run bash "$TOOL" --cwd "$REPO" --branch master --expect "$(_expect)"
  assert_failure 4

  run bash "$TOOL" --cwd "$REPO" --branch main --expect "$(_remote_head main)"
  assert_failure 4
}

@test "a default branch that is not main or master is refused" {
  # A repository whose default is `develop`: the name list cannot cover it, so
  # the remote has to be asked.
  DEV_ORIGIN="$TMP/develop.git"
  git init -q --bare --initial-branch=develop "$DEV_ORIGIN"
  DEV_REPO="$TMP/develop-repo"
  git init -q --initial-branch=develop "$DEV_REPO"
  _config "$DEV_REPO"
  git -C "$DEV_REPO" remote add origin "$DEV_ORIGIN"
  echo one >"$DEV_REPO/f.txt"
  git -C "$DEV_REPO" add -A
  git -C "$DEV_REPO" commit -q -m "initial"
  git -C "$DEV_REPO" push -q -u origin develop
  git -C "$DEV_REPO" fetch -q origin
  git -C "$DEV_REPO" remote set-head origin --auto
  printf '{ "workspace": { "allow_force_push": true } }\n' >"$DEV_REPO/.devbot.project.jsonc"
  git -C "$DEV_REPO" checkout -q -b feat/d
  echo work >"$DEV_REPO/d.txt"
  git -C "$DEV_REPO" add -A
  git -C "$DEV_REPO" commit -q -m "work"
  git -C "$DEV_REPO" push -q -u origin feat/d

  run bash "$TOOL" --cwd "$DEV_REPO" --branch develop --expect "$(git -C "$DEV_REPO" rev-parse origin/develop)"
  assert_failure 4

  run bash "$TOOL" --cwd "$DEV_REPO" --branch feat/d --expect "$(git -C "$DEV_REPO" rev-parse origin/feat/d)"
  assert_success
}

@test "a deleted remote HEAD still protects the real default branch" {
  # `git remote set-head origin -d` leaves no local answer; the remote must be
  # asked rather than trusted to have `main`.
  DEV_ORIGIN="$TMP/develop2.git"
  git init -q --bare --initial-branch=develop "$DEV_ORIGIN"
  DEV_REPO="$TMP/develop2-repo"
  git init -q --initial-branch=develop "$DEV_REPO"
  _config "$DEV_REPO"
  git -C "$DEV_REPO" remote add origin "$DEV_ORIGIN"
  echo one >"$DEV_REPO/f.txt"
  git -C "$DEV_REPO" add -A
  git -C "$DEV_REPO" commit -q -m "initial"
  git -C "$DEV_REPO" push -q -u origin develop
  printf '{ "workspace": { "allow_force_push": true } }\n' >"$DEV_REPO/.devbot.project.jsonc"
  git -C "$DEV_REPO" remote set-head origin -d

  run bash "$TOOL" --cwd "$DEV_REPO" --branch develop --expect "$(git -C "$DEV_REPO" rev-parse origin/develop)"

  assert_failure 4
}

@test "a default branch renamed on the remote is still protected" {
  # `git fetch` never refreshes refs/remotes/origin/HEAD, so a branch renamed
  # develop -> trunk leaves the local answer stale. The remote must be asked.
  DEV_ORIGIN="$TMP/renamed.git"
  git init -q --bare --initial-branch=develop "$DEV_ORIGIN"
  DEV_REPO="$TMP/renamed-repo"
  git init -q --initial-branch=develop "$DEV_REPO"
  _config "$DEV_REPO"
  git -C "$DEV_REPO" remote add origin "$DEV_ORIGIN"
  echo one >"$DEV_REPO/f.txt"
  git -C "$DEV_REPO" add -A
  git -C "$DEV_REPO" commit -q -m "initial"
  git -C "$DEV_REPO" push -q -u origin develop
  git -C "$DEV_REPO" fetch -q origin
  git -C "$DEV_REPO" remote set-head origin --auto
  printf '{ "workspace": { "allow_force_push": true } }\n' >"$DEV_REPO/.devbot.project.jsonc"

  # Rename the default on the remote itself; the clone's origin/HEAD still says develop.
  git -C "$DEV_ORIGIN" branch -m develop trunk
  git -C "$DEV_ORIGIN" symbolic-ref HEAD refs/heads/trunk
  git -C "$DEV_REPO" fetch -q origin
  git -C "$DEV_REPO" checkout -q -b trunk origin/trunk

  run bash "$TOOL" --cwd "$DEV_REPO" --branch trunk --expect "$(git -C "$DEV_REPO" rev-parse origin/trunk)"

  assert_failure 4
}

@test "an expect value must be a sha, never a ref name" {
  _allow true

  # A ref name resolves against local state: once the branch is fetched it names
  # the colleague's tip, and the lease protects nothing.
  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect origin/feat/x

  assert_failure 2
  assert_output --partial "not a commit sha"
}

@test "a remote named by path cannot slip the default branch past the gate" {
  # Same repository, reached by URL rather than by its remote name: the local
  # refs/remotes/<remote>/HEAD the name lookup uses does not exist here, so the
  # answer has to come from the remote itself.
  DEV_ORIGIN="$TMP/develop3.git"
  git init -q --bare --initial-branch=develop "$DEV_ORIGIN"
  DEV_REPO="$TMP/develop3-repo"
  git init -q --initial-branch=develop "$DEV_REPO"
  _config "$DEV_REPO"
  git -C "$DEV_REPO" remote add origin "$DEV_ORIGIN"
  echo one >"$DEV_REPO/f.txt"
  git -C "$DEV_REPO" add -A
  git -C "$DEV_REPO" commit -q -m "initial"
  git -C "$DEV_REPO" push -q -u origin develop
  printf '{ "workspace": { "allow_force_push": true } }\n' >"$DEV_REPO/.devbot.project.jsonc"

  run bash "$TOOL" --cwd "$DEV_REPO" --branch develop --remote "$DEV_ORIGIN" \
    --expect "$(git -C "$DEV_REPO" rev-parse origin/develop)"

  assert_failure 4
}

@test "an undeterminable default branch refuses the push" {
  # An empty remote has no HEAD to name, and silence is not evidence of safety.
  EMPTY="$TMP/empty.git"
  git init -q --bare "$EMPTY"
  BARE_REPO="$TMP/lonely"
  git init -q --initial-branch=feat/lonely "$BARE_REPO"
  _config "$BARE_REPO"
  git -C "$BARE_REPO" remote add origin "$EMPTY"
  printf '{ "workspace": { "allow_force_push": true } }\n' >"$BARE_REPO/.devbot.project.jsonc"
  git -C "$BARE_REPO" commit -q --allow-empty -m "work"

  run bash "$TOOL" --cwd "$BARE_REPO" --branch feat/lonely --expect ""

  assert_failure 6
  assert_output --partial "cannot determine the default branch"
}

@test "the lease refuses a push that would clobber a colleague's commit" {
  _allow true
  local stale
  stale="$(_expect)"
  OTHER="$TMP/other"
  git clone -q "$ORIGIN" "$OTHER"
  _config "$OTHER"
  git -C "$OTHER" checkout -q feat/x
  echo theirs >"$OTHER/theirs.txt"
  git -C "$OTHER" add -A
  git -C "$OTHER" commit -q -m "theirs"
  git -C "$OTHER" push -q origin feat/x

  _rewrite
  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$stale"

  assert_failure 1
  # The colleague's commit is still the remote tip: a bare --force would have eaten it.
  assert_equal "$(_remote_head feat/x)" "$(git -C "$OTHER" rev-parse HEAD)"
}

@test "a stale expect value rejects the push" {
  _allow true
  _rewrite
  local stale
  stale="$(git -C "$REPO" rev-parse feat/x)"

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$stale"

  assert_failure 1
  assert_output --partial "rejected"
}

@test "the first push of a branch leases to its absence" {
  _allow true
  git -C "$REPO" checkout -q -b feat/new
  git -C "$REPO" commit -q --allow-empty -m "new"

  run bash "$TOOL" --cwd "$REPO" --branch feat/new --expect ""

  assert_success
  assert_equal "$(_remote_head feat/new)" "$(git -C "$REPO" rev-parse HEAD)"
}

@test "a linked worktree reads the config of the project it belongs to" {
  _allow true
  WT="$TMP/wt"
  git -C "$REPO" worktree add -q -b feat/wt "$WT"
  git -C "$WT" commit -q --allow-empty -m "from the worktree"

  run bash "$TOOL" --cwd "$WT" --expect ""

  assert_success
  assert_equal "$(_remote_head feat/wt)" "$(git -C "$WT" rev-parse HEAD)"
}

@test "the registered owner's config wins over the checkout's own file" {
  # The registry says the outer directory is the project that owns this path,
  # so its switch is the one that binds — not the nearer .devbot.project.jsonc.
  OUTER="$TMP/mono"
  git init -q --bare --initial-branch=main "$TMP/mono.git"
  git init -q --initial-branch=main "$OUTER"
  _config "$OUTER"
  git -C "$OUTER" remote add origin "$TMP/mono.git"
  printf '{ "workspace": { "allow_force_push": true } }\n' >"$OUTER/.devbot.project.jsonc"
  echo one >"$OUTER/f.txt"
  git -C "$OUTER" add -A
  git -C "$OUTER" commit -q -m "initial"
  git -C "$OUTER" push -q -u origin main
  git -C "$OUTER" checkout -q -b feat/owner
  git -C "$OUTER" commit -q --allow-empty -m "work"
  git -C "$OUTER" push -q -u origin feat/owner

  # An inner project that says no, and a registry that names only the outer one.
  INNER="$OUTER/inner"
  git init -q --initial-branch=feat/inner "$INNER"
  _config "$INNER"
  git -C "$INNER" remote add origin "$TMP/mono.git"
  printf '{ "workspace": { "allow_force_push": false } }\n' >"$INNER/.devbot.project.jsonc"
  git -C "$INNER" commit -q --allow-empty -m "inner"
  printf '{ "projects": ["%s"] }\n' "$OUTER" >"$GLOBAL"

  run bash "$TOOL" --cwd "$INNER" --branch feat/inner --expect ""

  assert_success
}

@test "an expect value may be a SHA-256 width object id" {
  _allow true

  # 64 hex characters is a full id in a SHA-256 repository: the gate must not
  # reject it. (The lease then fails, which is a push result, not a usage error.)
  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$(printf '0%.0s' $(seq 64))"
  assert_failure 1
  refute_output --partial "not a commit sha"

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$(printf '0%.0s' $(seq 65))"
  assert_failure 2
  assert_output --partial "not a commit sha"
}

@test "the owner is resolved from the path acted on, not the git toplevel" {
  # One checkout, two registered projects inside it: the inner one owns its own
  # directory and its switch is the one that binds there.
  MONO="$TMP/mono-repo"
  git init -q --bare --initial-branch=main "$TMP/mono2.git"
  git init -q --initial-branch=main "$MONO"
  _config "$MONO"
  git -C "$MONO" remote add origin "$TMP/mono2.git"
  printf '{ "workspace": { "allow_force_push": false } }\n' >"$MONO/.devbot.project.jsonc"
  echo one >"$MONO/f.txt"
  git -C "$MONO" add -A
  git -C "$MONO" commit -q -m "initial"
  git -C "$MONO" push -q -u origin main

  SERVICE="$MONO/svc"
  mkdir -p "$SERVICE/src"
  printf '{ "workspace": { "allow_force_push": true } }\n' >"$SERVICE/.devbot.project.jsonc"
  git -C "$MONO" checkout -q -b feat/mono
  git -C "$MONO" commit -q --allow-empty -m "work"
  git -C "$MONO" push -q -u origin feat/mono
  printf '{ "projects": ["%s"] }\n' "$SERVICE" >"$GLOBAL"

  run bash "$TOOL" --cwd "$SERVICE/src" --branch feat/mono --expect "$(git -C "$MONO" rev-parse origin/feat/mono)"

  assert_success
}

@test "a pushurl pointing at another repository is what gets validated" {
  # The fetch URL's default says the branch is safe; the push URL's default IS
  # that branch. Validating the fetch URL would destroy it.
  FETCH_ORIGIN="$TMP/fetch.git"
  PUSH_ORIGIN="$TMP/push.git"
  for bare in "$FETCH_ORIGIN" "$PUSH_ORIGIN"; do
    git init -q --bare --initial-branch=develop "$bare"
  done
  # The push destination's default is the branch we are about to rewrite.
  git init -q --initial-branch=feat/x "$TMP/seed-push"
  _config "$TMP/seed-push"
  git -C "$TMP/seed-push" remote add origin "$PUSH_ORIGIN"
  git -C "$TMP/seed-push" commit -q --allow-empty -m "on feat/x"
  git -C "$TMP/seed-push" push -q -u origin feat/x
  git -C "$PUSH_ORIGIN" symbolic-ref HEAD refs/heads/feat/x

  REPO2="$TMP/pushurl-repo"
  git init -q --initial-branch=feat/x "$REPO2"
  _config "$REPO2"
  git -C "$REPO2" remote add origin "$FETCH_ORIGIN"
  git -C "$REPO2" config --add remote.origin.pushurl "$PUSH_ORIGIN"
  printf '{ "workspace": { "allow_force_push": true } }\n' >"$REPO2/.devbot.project.jsonc"
  git -C "$REPO2" fetch -q origin
  git -C "$REPO2" commit -q --allow-empty -m "local work"

  run bash "$TOOL" --cwd "$REPO2" --branch feat/x --expect ""

  assert_failure 4
}

@test "a remote with several push destinations is refused" {
  _allow true
  git -C "$REPO" config --add remote.origin.pushurl "$ORIGIN"
  git -C "$REPO" config --add remote.origin.pushurl "$TMP/second.git"
  git init -q --bare --initial-branch=main "$TMP/second.git"

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$(_expect)"

  assert_failure 6
  assert_output --partial "push destinations"
}

@test "a single pushurl on the same repository still publishes" {
  _allow true
  git -C "$REPO" config --add remote.origin.pushurl "$ORIGIN"
  local expect
  expect="$(_expect)"
  _rewrite

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$expect"

  assert_success
  assert_equal "$(_remote_head feat/x)" "$(git -C "$REPO" rev-parse HEAD)"
}

@test "a detached HEAD is refused, not guessed at" {
  _allow true
  git -C "$REPO" checkout -q --detach

  run bash "$TOOL" --cwd "$REPO" --expect "$(_expect)"

  assert_failure 5
  assert_output --partial "detached"
}

@test "an unknown branch is a usage error" {
  _allow true

  run bash "$TOOL" --cwd "$REPO" --branch nope --expect "$(_expect)"

  assert_failure 2
  assert_output --partial "no local branch nope"
}

@test "a path outside a repository is a usage error" {
  _allow true
  NOT_A_REPO="$TMP/plain"
  mkdir -p "$NOT_A_REPO"

  run bash "$TOOL" --cwd "$NOT_A_REPO" --expect ""

  assert_failure 2
  assert_output --partial "not a git repository"
}
