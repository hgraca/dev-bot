#!/usr/bin/env bats
# =============================================================================
# src/agentic/git/tests/git_force_push_tests.bats
# Guards the force-push contract: the config gate, the default-branch refusal
# (including one that is not main/master, and one read from the remote itself),
# the lease that keeps a bare `--force` from ever running, the
# worktree-to-project config lookup, and the report a landing push prints —
# withheld by --silent.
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

@test "--cwd takes a registered project name" {
  _allow true
  local remote_before
  remote_before="$(_remote_head feat/x)"
  _rewrite
  local cfg="$TMP/registry.jsonc"
  printf '{"projects": ["%s"]}\n' "$REPO" >"$cfg"

  run env DEV_BOT_GLOBAL_CONFIG="$cfg" bash "$TOOL" --cwd repo --branch feat/x --expect "$remote_before"

  assert_success
  assert_equal "$(_remote_head feat/x)" "$(git -C "$REPO" rev-parse HEAD)"
}

@test "a successful push reports the branch, the ls-remote output and the head" {
  _allow true
  local remote_before new_head
  remote_before="$(_remote_head feat/x)"
  _rewrite
  new_head="$(git -C "$REPO" rev-parse HEAD)"

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$remote_before"

  assert_success
  assert_output --partial "force-pushed feat/x to origin"
  assert_output --partial "refs/heads/feat/x"
  assert_output --partial "remote head: $new_head"
}

@test "--silent prints nothing when the push succeeds" {
  _allow true
  local remote_before
  remote_before="$(_remote_head feat/x)"
  _rewrite

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$remote_before" --silent

  assert_success
  assert_output ""
  # Silence is not a skipped push: the rewrite
  # still landed.
  assert_equal "$(_remote_head feat/x)" "$(git -C "$REPO" rev-parse HEAD)"
}

@test "--silent still reports a failure" {
  _allow true
  _rewrite
  local stale
  stale="$(git -C "$REPO" rev-parse feat/x)"

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$stale" --silent

  assert_failure 1
  assert_output --partial "rejected"
}

@test "the reported head is read from the push destination, not the fetch URL" {
  # A pushurl pushes elsewhere: the fetch URL
  # would report a head this push never touched.
  PUSH_ONLY="$TMP/pushonly.git"
  git init -q --bare --initial-branch=main "$PUSH_ONLY"
  _allow true
  git -C "$REPO" push -q "$PUSH_ONLY" main:main
  git -C "$REPO" config --add remote.origin.pushurl "$PUSH_ONLY"
  git -C "$REPO" checkout -q -b feat/pushurl
  git -C "$REPO" commit -q --allow-empty -m "work"

  run bash "$TOOL" --cwd "$REPO" --branch feat/pushurl --expect ""

  assert_success
  assert_output --partial "remote head: $(git -C "$PUSH_ONLY" rev-parse refs/heads/feat/pushurl)"
}

@test "a landed push warns when its head cannot be read, and still exits 0" {
  # The read is a second round trip: failing it must not turn a push that
  # actually landed into a failed publish.
  _allow true
  local remote_before real_git shim
  remote_before="$(_remote_head feat/x)"
  _rewrite
  real_git="$(command -v git)"
  shim="$TMP/shim"
  mkdir -p "$shim"
  cat >"$shim/git" <<SHIM
#!/usr/bin/env bash
last="\${!#}"
if [[ "\${1:-}" == ls-remote && "\$last" == refs/heads/* ]]; then
  echo "fatal: could not read from remote repository" >&2
  exit 128
fi
exec "$real_git" "\$@"
SHIM
  chmod +x "$shim/git"
  PATH="$shim:$PATH"

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$remote_before"

  assert_success
  assert_output --partial "force-pushed feat/x to origin"
  assert_output --partial "WARN"
  assert_output --partial "could not be read"
  assert_equal "$(_remote_head feat/x)" "$(git -C "$REPO" rev-parse HEAD)"
}

@test "a credential-bearing remote URL is never echoed back" {
  # --remote accepts a URL, and a URL can carry a token: the new report must
  # not become the place it leaks from.
  CRED_REMOTE="$TMP/cred.git"
  git init -q --bare --initial-branch=main "$CRED_REMOTE"
  _allow true
  git -C "$REPO" push -q "$CRED_REMOTE" main:main
  git -C "$REPO" checkout -q -b feat/cred
  git -C "$REPO" commit -q --allow-empty -m "work"

  run bash "$TOOL" --cwd "$REPO" --branch feat/cred --expect "" \
    --remote "file://user:s3cret@$CRED_REMOTE"

  assert_success
  assert_output --partial "force-pushed feat/cred to file://***@"
  refute_output --partial "s3cret"
}

@test "a direct URL is validated at the destination git rewrites it to" {
  # insteadOf rewrites a URL argument at push time: validating the URL as
  # written would guard a repository the push never reaches.
  REWRITTEN="$TMP/rewritten.git"
  git init -q --bare --initial-branch=main "$REWRITTEN"
  _allow true
  git -C "$REPO" push -q "$REWRITTEN" main:main
  git -C "$REPO" config url."$REWRITTEN".insteadOf "$TMP/spelled.git"
  git -C "$REPO" checkout -q -b feat/alias
  git -C "$REPO" commit -q --allow-empty -m "work"

  run bash "$TOOL" --cwd "$REPO" --branch feat/alias --expect "" --remote "$TMP/spelled.git"

  assert_success
  assert_output --partial "force-pushed feat/alias to $REWRITTEN"
  assert_output --partial "remote head: $(git -C "$REWRITTEN" rev-parse refs/heads/feat/alias)"
}

@test "a direct URL git rewrites only at push time is refused" {
  # pushInsteadOf is push-only, so `ls-remote --get-url` never sees it and the
  # destination cannot be validated: refuse rather than guard the wrong repo.
  # The spelled-out URL is a real, valid repository on purpose — otherwise the
  # gate would refuse it for being unreachable, not for being rewritten.
  ELSEWHERE="$TMP/elsewhere.git"
  SPELLED="$TMP/spelled2.git"
  for bare in "$ELSEWHERE" "$SPELLED"; do
    git init -q --bare --initial-branch=main "$bare"
    git -C "$REPO" push -q "$bare" main:main
  done
  _allow true
  git -C "$REPO" config url."$ELSEWHERE".pushInsteadOf "$SPELLED"
  git -C "$REPO" checkout -q -b feat/alias2
  git -C "$REPO" commit -q --allow-empty -m "work"

  run bash "$TOOL" --cwd "$REPO" --branch feat/alias2 --expect "" --remote "$SPELLED"

  assert_failure 6
  assert_output --partial "pushInsteadOf"
  [ -z "$(git -C "$ELSEWHERE" for-each-ref refs/heads/feat/alias2)" ]
}

@test "overlapping rewrites are refused where git prefers pushInsteadOf" {
  # Git matches pushInsteadOf against the URL as given and lets it beat
  # insteadOf, so a check made after the insteadOf lookup would validate the
  # middle repository and push past the default-branch gate.
  MID="$TMP/mid.git"
  OTHER="$TMP/other.git"
  for bare in "$MID" "$OTHER"; do
    git init -q --bare --initial-branch=main "$bare"
    git -C "$REPO" push -q "$bare" main:main
  done
  _allow true
  git -C "$REPO" config url."$MID".insteadOf "$TMP/combo.git"
  git -C "$REPO" config url."$OTHER".pushInsteadOf "$TMP/combo.git"
  git -C "$REPO" checkout -q -b feat/combo
  git -C "$REPO" commit -q --allow-empty -m "work"

  run bash "$TOOL" --cwd "$REPO" --branch feat/combo --expect "" --remote "$TMP/combo.git"

  assert_failure 6
  assert_output --partial "pushInsteadOf"
  [ -z "$(git -C "$OTHER" for-each-ref refs/heads/feat/combo)" ]
}

@test "an insteadOf destination is not re-checked against pushInsteadOf" {
  # Git does not chain the rewrites: insteadOf puts the push on the middle
  # repository, whose own pushInsteadOf rule is never applied.
  MID2="$TMP/mid2.git"
  OTHER2="$TMP/other2.git"
  for bare in "$MID2" "$OTHER2"; do
    git init -q --bare --initial-branch=main "$bare"
    git -C "$REPO" push -q "$bare" main:main
  done
  _allow true
  git -C "$REPO" config url."$MID2".insteadOf "$TMP/combo2.git"
  git -C "$REPO" config url."$OTHER2".pushInsteadOf "$MID2"
  git -C "$REPO" checkout -q -b feat/combo2
  git -C "$REPO" commit -q --allow-empty -m "work"

  run bash "$TOOL" --cwd "$REPO" --branch feat/combo2 --expect "" --remote "$TMP/combo2.git"

  assert_success
  assert_output --partial "force-pushed feat/combo2 to $MID2"
  assert_output --partial "remote head: $(git -C "$MID2" rev-parse refs/heads/feat/combo2)"
  [ -z "$(git -C "$OTHER2" for-each-ref refs/heads/feat/combo2)" ]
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

@test "a polyrepo session's governing switch agrees with project-for-path" {
  POLY="$TMP/poly"
  mkdir -p "$POLY"
  printf '{ "workspace": { "type": "polyrepo", "allow_force_push": true } }\n' \
    >"$POLY/.devbot.project.jsonc"
  printf '{ "projects": ["%s", "%s"] }\n' "$POLY" "$REPO" >"$GLOBAL"
  _allow false
  _rewrite
  local pfp="$MODULE_DIR/../../tools/devbot-cli/tools/project-for-path.mcp.sh"

  run bash "$pfp" "$REPO/file.txt" --key allow-force-push \
    --global-config "$GLOBAL" --session-root "$POLY"
  assert_success
  assert_output "true"

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$(_expect)" \
    --session-root "$POLY"
  assert_success
  assert_equal "$(_remote_head feat/x)" "$(git -C "$REPO" rev-parse HEAD)"
}

@test "outside the polyrepo the child's own switch governs both tools" {
  POLY="$TMP/poly"
  mkdir -p "$POLY"
  printf '{ "workspace": { "type": "polyrepo", "allow_force_push": true } }\n' \
    >"$POLY/.devbot.project.jsonc"
  printf '{ "projects": ["%s", "%s"] }\n' "$POLY" "$REPO" >"$GLOBAL"
  _allow false
  local remote_before pfp
  remote_before="$(_remote_head feat/x)"
  _rewrite
  pfp="$MODULE_DIR/../../tools/devbot-cli/tools/project-for-path.mcp.sh"

  run bash "$pfp" "$REPO/file.txt" --key allow-force-push \
    --global-config "$GLOBAL" --session-root "$REPO"
  assert_success
  assert_output "false"

  run bash "$TOOL" --cwd "$REPO" --branch feat/x --expect "$remote_before" \
    --session-root "$REPO"
  assert_failure 3
  assert_output --partial "allow_force_push"
  assert_equal "$(_remote_head feat/x)" "$remote_before"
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
