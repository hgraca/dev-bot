#!/usr/bin/env bats
# =============================================================================
# src/agentic/git/tests/worktree_tests.bats
# Tests for the worktree helper (tools/worktree.sh).
#
# Hermetic: "origin" is a local bare repo created inside a sandbox, so no
# network is ever touched. All worktrees land under <devbot_dir>/worktrees/ and
# are removed with the sandbox.
# =============================================================================

# The developer's PATH, restored after every test: setup prepends the sandbox's
# docker stub so no test can reach the real daemon.
ORIGINAL_PATH="$PATH"

setup() {
  bats_require_minimum_version 1.5.0
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"

  SCRIPT="$MODULE_DIR/tools/worktree.sh"

  SANDBOX="$(mktemp -d)"
  ORIGIN="$SANDBOX/origin.git"
  WORK="$SANDBOX/work"
  WORKTREES="$WORK/.agents/worktrees"

  git init --bare -q --initial-branch=main "$ORIGIN"

  git init -q --initial-branch=main "$WORK"
  # Hermetic: pin the project config (devbot_dir + workflow) so the machine's
  # real global config is never consulted; excluded so it doesn't dirty the tree.
  printf '.devbot.project.jsonc\nvendor/\nnode_modules/\n' > "$WORK/.git/info/exclude"
  printf '{ "devbot_dir": ".agents", "workspace": { "workflow": "worktrees" } }\n' > "$WORK/.devbot.project.jsonc"
  git -C "$WORK" config user.email "test@test.com"
  git -C "$WORK" config user.name "Test"
  # Hermetic: don't inherit the developer's global signing config.
  git -C "$WORK" config commit.gpgsign false
  git -C "$WORK" config tag.gpgsign false

  printf 'base\n' > "$WORK/file.txt"
  git -C "$WORK" add -A
  git -C "$WORK" commit -qm "base"
  git -C "$WORK" remote add origin "$ORIGIN"
  git -C "$WORK" push -q origin main
  git -C "$WORK" fetch -q origin
  git -C "$WORK" remote set-head origin --auto >/dev/null 2>&1 || true

  # Hermetic docker: `remove` tears down the environment booted for the worktree,
  # so the sandbox gets its own docker that records what it is asked and answers
  # from fixtures. Without it every test would reach the real daemon.
  mkdir -p "$SANDBOX/bin"
  cat > "$SANDBOX/bin/docker" <<'DOCKER_STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${DOCKER_LOG:-/dev/null}"
case "$1" in
  ps)
    if [[ -n "${DOCKER_PS_FAIL:-}" ]]; then
      echo "Cannot connect to the Docker daemon" >&2
      exit 1
    fi
    case "$*" in
      # the same server-side filter the tool uses to ask who mounts a volume
      *volume=*)
        if [[ -n "${DOCKER_VOLUME_QUERY_FAIL:-}" ]]; then
          echo "Cannot connect to the Docker daemon" >&2
          exit 1
        fi
        cat "${DOCKER_VOLUME_MOUNTERS:-/dev/null}"
        ;;
      *) cat "${DOCKER_PS:-/dev/null}" ;;
    esac
    ;;
  inspect)
    case "$*" in
      *NetworkSettings*) cat "${DOCKER_INSPECT_NETWORKS:-/dev/null}" ;;
      *Mounts*) cat "${DOCKER_INSPECT_MOUNTS:-/dev/null}" ;;
    esac
    ;;
  volume)
    case "$2" in
      ls) cat "${DOCKER_VOLUMES:-/dev/null}" ;;
      *) exit 0 ;;
    esac
    ;;
  network)
    case "$2" in
      ls) cat "${DOCKER_NETWORKS:-/dev/null}" ;;
      inspect) printf '%s\n' "${DOCKER_NETWORK_ATTACHED:-0}" ;;
      *) exit 0 ;;
    esac
    ;;
esac
exit 0
DOCKER_STUB
  chmod +x "$SANDBOX/bin/docker"
  export PATH="$SANDBOX/bin:$ORIGINAL_PATH"
}

teardown() {
  export PATH="$ORIGINAL_PATH"
  rm -rf "$SANDBOX" 2>/dev/null || true
}

# Run the helper from the main checkout's working tree.
worktree() {
  run bash -c "cd '$WORK' && bash '$SCRIPT' $*"
}

# ── create ───────────────────────────────────────────────────────────────────

@test "create: makes a branch worktree under <devbot_dir>/worktrees, based on origin/main" {
  worktree create feat/add-login --no-link

  assert_success
  assert_output "$WORKTREES/feat-add-login"
  assert [ -d "$WORKTREES/feat-add-login" ]
  assert_equal "$(git -C "$WORKTREES/feat-add-login" branch --show-current)" "feat/add-login"
  assert_equal "$(git -C "$WORKTREES/feat-add-login" rev-parse HEAD)" \
    "$(git -C "$WORK" rev-parse origin/main)"
}

@test "create --base: cuts the worktree from the given ref, not origin/main" {
  git -C "$WORK" checkout -q -b release/v1.9
  printf 'release\n' >> "$WORK/file.txt"
  git -C "$WORK" commit -qam "release work"
  git -C "$WORK" push -q origin release/v1.9
  git -C "$WORK" checkout -q main

  worktree create feat/from-release --base origin/release/v1.9 --no-link

  assert_success
  assert_equal "$(git -C "$WORKTREES/feat-from-release" rev-parse HEAD)" \
    "$(git -C "$WORK" rev-parse origin/release/v1.9)"
  assert_not_equal "$(git -C "$WORKTREES/feat-from-release" rev-parse HEAD)" \
    "$(git -C "$WORK" rev-parse origin/main)"
}

@test "create --base: refuses a ref that does not resolve" {
  worktree create feat/bad-base --base does-not-exist --no-link

  assert_failure
  assert_output --partial "does not resolve"
}

@test "create --base HEAD: resolves HEAD in the invoking worktree, not the main checkout" {
  worktree create feat/caller --no-link
  assert_success
  local caller="$WORKTREES/feat-caller"
  printf 'caller\n' >> "$caller/file.txt"
  git -C "$caller" commit -qam "caller work"
  local caller_head main_head
  caller_head="$(git -C "$caller" rev-parse HEAD)"
  main_head="$(git -C "$WORK" rev-parse HEAD)"
  assert_not_equal "$caller_head" "$main_head"

  run bash -c "cd '$caller' && bash '$SCRIPT' create feat/from-head --base HEAD --no-link"

  assert_success
  assert_equal "$(git -C "$WORKTREES/feat-from-head" rev-parse HEAD)" "$caller_head"
}

@test "create --project: creates the worktree in the named project from outside it" {
  run bash -c "cd '$SANDBOX' && bash '$SCRIPT' create feat/from-elsewhere --project '$WORK' --no-link"

  assert_success
  assert_output "$WORKTREES/feat-from-elsewhere"
  assert [ -d "$WORKTREES/feat-from-elsewhere" ]
}

@test "create: copies the static-analysis cache from the main checkout" {
  mkdir -p "$WORK/storage/cache/static_analysis/phpstan-tmp"
  printf 'warm\n' > "$WORK/storage/cache/static_analysis/phpstan-tmp/cache_file"

  worktree create feat/with-cache --no-link

  assert_success
  assert [ -f "$WORKTREES/feat-with-cache/storage/cache/static_analysis/phpstan-tmp/cache_file" ]
}

@test "create: refuses a repository with no commits" {
  local empty="$SANDBOX/empty"
  git init -q --initial-branch=main "$empty"

  run bash -c "cd '$empty' && bash '$SCRIPT' create feat/nope --no-link"

  assert_failure
  assert_output --partial "FATAL:"
  assert_output --partial "has no commits"
  assert_output --partial "initial commit"
}

@test "create --project: a named project with no commits asks for an initial commit" {
  local empty="$SANDBOX/empty"
  git init -q --initial-branch=main "$empty"

  run bash -c "cd '$WORK' && bash '$SCRIPT' create feat/nope --project '$empty' --no-link"

  assert_failure
  assert_output --partial "initial commit"
  refute_output --partial "pass --project"
}

@test "enabled: refuses a polyrepo project and points at --project" {
  local sup="$SANDBOX/polyrepo"
  git init -q --initial-branch=main "$sup"
  printf '{ "workspace": { "type": "polyrepo", "workflow": "worktrees" } }\n' > "$sup/.devbot.project.jsonc"

  run bash -c "cd '$sup' && bash '$SCRIPT' enabled"

  assert_failure
  assert_output --partial "is a polyrepo project"
  assert_output --partial "--project"
}

@test "create: refuses a polyrepo project even when it has commits" {
  local sup="$SANDBOX/polyrepo"
  git init -q --initial-branch=main "$sup"
  git -C "$sup" config user.email "test@test.com"
  git -C "$sup" config user.name "Test"
  git -C "$sup" config commit.gpgsign false
  printf 'base\n' > "$sup/file.txt"
  git -C "$sup" add -A
  git -C "$sup" commit -qm "base"
  printf '{ "workspace": { "type": "polyrepo", "workflow": "worktrees" } }\n' > "$sup/.devbot.project.jsonc"

  run bash -c "cd '$sup' && bash '$SCRIPT' create feat/nope --no-link"
  assert_failure
  assert_output --partial "is a polyrepo project"
  assert_output --partial "--project"

  run bash -c "cd '$WORK' && bash '$SCRIPT' create feat/nope --project '$sup' --no-link"
  assert_failure
  assert_output --partial "is a polyrepo project"
}

@test "create: the new branch has no upstream (--no-track)" {
  worktree create feat/untracked

  run git -C "$WORKTREES/feat-untracked" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}'

  assert_failure
}

@test "create: derives the slug from the branch name" {
  worktree create feature/deep/nested

  assert_success
  assert [ -d "$WORKTREES/feature-deep-nested" ]
}

@test "create: the new worktree is usable the moment create returns" {
  worktree create feat/usable --no-link

  assert_success

  local path="$WORKTREES/feat-usable" physical
  physical="$(cd "$path" && pwd -P)"
  run git -C "$path" status --porcelain
  assert_success
  run git -C "$path" rev-parse --show-toplevel
  assert_success
  assert_output "$physical"
}

@test "create: ignores the worktrees dir so it never pollutes status" {
  worktree create feat/clean

  assert_success
  run grep -F ".agents/worktrees/" "$WORK/.git/info/exclude"
  assert_success

  run bash -c "cd '$WORK' && git status --porcelain"
  assert_success
  refute_output --partial "worktrees"
}

@test "create: warns but proceeds when the main checkout is dirty" {
  printf 'dirty\n' >> "$WORK/file.txt"

  worktree create feat/dirty

  assert_success
  assert_output --partial "WARN:"
  assert [ -d "$WORKTREES/feat-dirty" ]
}

@test "create: refuses when the branch already exists" {
  git -C "$WORK" branch feat/existing

  worktree create feat/existing

  assert_failure
  assert_output --partial "FATAL:"
}

@test "create: refuses when the worktree path already exists" {
  worktree create feat/twice
  assert_success

  worktree create feat/twice

  assert_failure
  assert_output --partial "FATAL:"
}

@test "create --help: prints usage" {
  worktree create --help

  assert_success
  assert_output --partial "Usage: worktree.sh"
}

# ── create: dependency linking ───────────────────────────────────────────────

@test "create: hard-links vendor and node_modules from the main checkout by default" {
  mkdir -p "$WORK/vendor" "$WORK/node_modules"
  printf 'v\n' > "$WORK/vendor/a.txt"
  printf 'n\n' > "$WORK/node_modules/b.txt"

  worktree create feat/links

  assert_success
  local wt="$WORKTREES/feat-links"
  assert [ -d "$wt/vendor" ]
  assert [ -d "$wt/node_modules" ]
  # -ef is true only for the same inode — i.e. a genuine hard link, not a copy.
  assert [ "$WORK/vendor/a.txt" -ef "$wt/vendor/a.txt" ]
  assert [ "$WORK/node_modules/b.txt" -ef "$wt/node_modules/b.txt" ]
}

@test "create: --link replaces the default dependency dirs" {
  mkdir -p "$WORK/vendor" "$WORK/lib"
  printf 'v\n' > "$WORK/vendor/a.txt"
  printf 'l\n' > "$WORK/lib/a.txt"

  worktree create feat/lib --link lib

  assert_success
  local wt="$WORKTREES/feat-lib"
  assert [ -d "$wt/lib" ]
  assert [ "$WORK/lib/a.txt" -ef "$wt/lib/a.txt" ]
  assert [ ! -e "$wt/vendor" ]
  assert [ ! -e "$wt/node_modules" ]
}

@test "create: --no-link skips all dependency linking" {
  mkdir -p "$WORK/vendor"
  printf 'v\n' > "$WORK/vendor/a.txt"

  worktree create feat/nolink --no-link

  assert_success
  assert [ ! -e "$WORKTREES/feat-nolink/vendor" ]
}

@test "create: warns and proceeds when a dependency dir is absent in the main checkout" {
  # No manifest: neither dir is used, so no advice.
  # (ARC-1125 review, finding 2.)
  worktree create feat/nodeps

  assert_success
  assert_output --partial "WARN:"
  assert_output --partial "no node_modules/ in the main checkout — skipping (--no-link drops it)"
  assert_output --partial "no vendor/ in the main checkout — skipping (--no-link drops it)"
  refute_output --partial "install it"
  assert [ -d "$WORKTREES/feat-nodeps" ]
}

@test "create: names the install remedy only for a dir the checkout declares" {
  printf '{"name":"fixture"}\n' > "$WORK/package.json"

  worktree create feat/nodeps-declared

  assert_success
  # Only node_modules has a manifest here.
  assert_output --partial "no node_modules/ in the main checkout — install it in this worktree"
  assert_output --partial "or there for every later one"
  assert_output --partial "no vendor/ in the main checkout — skipping (--no-link drops it)"
  assert [ -d "$WORKTREES/feat-nodeps-declared" ]
}

@test "create: warns and leaves an existing dependency dir untouched" {
  # A tracked dir of the same name arrives with the checkout — linking must not
  # clobber it.
  mkdir -p "$WORK/vendor"
  printf 'tracked\n' > "$WORK/vendor/tracked.txt"
  git -C "$WORK" add -f vendor/tracked.txt
  git -C "$WORK" commit -qm "track vendor"
  git -C "$WORK" push -q origin main
  git -C "$WORK" fetch -q origin

  worktree create feat/dest-exists

  assert_success
  assert_output --partial "WARN:"
  assert_equal "$(cat "$WORKTREES/feat-dest-exists/vendor/tracked.txt")" "tracked"
}

@test "create: ignores a linked dir in the worktree so remove still works" {
  mkdir -p "$WORK/lib"
  printf 'l\n' > "$WORK/lib/a.txt"

  worktree create feat/ignored --link lib
  assert_success

  local wt="$WORKTREES/feat-ignored"
  assert [ "$WORK/lib/a.txt" -ef "$wt/lib/a.txt" ]
  run bash -c "cd '$wt' && git status --porcelain"
  assert_success
  refute_output --partial "lib"

  worktree remove feat/ignored
  assert_success
}

@test "create: refuses an absolute --link dir" {
  worktree create feat/abs --link /etc

  assert_failure
  assert_output --partial "FATAL:"
}

@test "create: refuses a --link dir containing .." {
  worktree create feat/dotdot --link ../evil

  assert_failure
  assert_output --partial "FATAL:"
}

@test "create: warns, rolls back, and proceeds when hard-linking fails" {
  mkdir -p "$WORK/vendor" "$SANDBOX/bin"
  printf 'v\n' > "$WORK/vendor/a.txt"
  # Stub cp to fail, forcing the rollback branch deterministically.
  printf '#!/usr/bin/env bash\nexit 1\n' > "$SANDBOX/bin/cp"
  chmod +x "$SANDBOX/bin/cp"

  run env PATH="$SANDBOX/bin:$PATH" bash -c "cd '$WORK' && bash '$SCRIPT' create feat/cpfail"

  assert_success
  assert_output --partial "WARN:"
  assert [ -d "$WORKTREES/feat-cpfail" ]
  assert [ ! -e "$WORKTREES/feat-cpfail/vendor" ]
  assert [ -f "$WORK/vendor/a.txt" ]
}

@test "create: --link without a value is fatal" {
  worktree create feat/x --link

  assert_failure
  assert_output --partial "FATAL:"
}

@test "create: an unknown option is fatal" {
  worktree create feat/x --bogus

  assert_failure
  assert_output --partial "FATAL:"
}

@test "create: two positional args is fatal" {
  worktree create feat/x extra

  assert_failure
  assert_output --partial "FATAL:"
}

# ── create: runtime state ────────────────────────────────────────────────────

# Runtime state the project reads but git does not carry: a kubeconfig, the
# certificates it trusts, the .env its Makefile includes. Copied when the
# project derives it per worktree, linked when the write is meant to be shared:
# a link lets a make target append into the main checkout's file.
@test "create: links the kubeconfig and certificates, copies .env" {
  mkdir -p "$WORK/.kube" "$WORK/.certs"
  printf 'apiVersion: v1\n' > "$WORK/.kube/config"
  printf 'pem\n' > "$WORK/.certs/tls.pem"
  printf 'APP=1\n' > "$WORK/.env"
  chmod 600 "$WORK/.env"

  worktree create feat/runtime

  assert_success
  local wt="$WORKTREES/feat-runtime"
  assert [ -L "$wt/.kube" ]
  assert [ -L "$wt/.certs" ]
  assert_equal "$(readlink "$wt/.kube")" "$WORK/.kube"
  assert_equal "$(cat "$wt/.kube/config")" "apiVersion: v1"

  # .env is a copy: a real file carrying the source's bytes and its mode.
  assert [ ! -L "$wt/.env" ]
  assert [ -f "$wt/.env" ]
  assert_equal "$(cat "$wt/.env")" "APP=1"
  assert_equal "$(ls -ld "$wt/.env" | cut -c1-10)" "-rw-------"
}

@test "create: copies the devbot configs a worktree's tools resolve against" {
  # Machine-local and gitignored, so a worktree without them reads the global
  # defaults instead of this project's module set. The project config keeps the
  # fixture's pins: resolution falls back to the global config without them.
  printf '{"devbot_dir":".agents","workspace":{"workflow":"worktrees"},"modules":{}}\n' \
    > "$WORK/.devbot.project.jsonc"
  printf '{"modules":{}}\n' > "$WORK/.devbot.global.jsonc"
  printf 'abc123\n' > "$WORK/.devbot.project.sha"

  worktree create feat/config

  assert_success
  local wt="$WORKTREES/feat-config" name
  for name in .devbot.global.jsonc .devbot.project.jsonc; do
    assert [ -f "$wt/$name" ]
    assert [ ! -L "$wt/$name" ]
    assert_equal "$(cat "$wt/$name")" "$(cat "$WORK/$name")"
    run bash -c "grep -qxF '/$name' '$WORK/.git/info/exclude'"
    assert_success
  done

  # The baseline stays behind: a matching hash would tell the first `devbot`
  # start the wiring is current, and this worktree has none.
  assert [ ! -e "$wt/.devbot.project.sha" ]
}

@test "create: a rewrite in the worktree leaves the main checkout's .env alone" {
  # The acceptance criterion behind the copy. The append comes first on purpose:
  # through a link it lands in the main checkout's file — the write-through the
  # copy exists to stop — while sed -i afterwards would have detached the link
  # and hidden it, passing against the old implementation.
  printf 'APP=1\n' > "$WORK/.env"

  worktree create feat/runtime-rewrite

  local wt="$WORKTREES/feat-runtime-rewrite"
  printf 'EXTRA=1\n' >> "$wt/.env"
  assert_equal "$(cat "$WORK/.env")" "APP=1"

  sed -i.bak 's/^APP=1$/APP=2/' "$wt/.env"
  rm -f "$wt/.env.bak"

  assert_equal "$(cat "$WORK/.env")" "APP=1"
  assert_equal "$(cat "$wt/.env")" "$(printf 'APP=2\nEXTRA=1')"
  # Neither .env appears as untracked: the copy is ignored by the shared exclude.
  assert_equal "$(git -C "$WORK" status --porcelain -- .env)" ""
  assert_equal "$(git -C "$wt" status --porcelain -- .env)" ""
}

@test "create: a second worktree gets its own copy, not the first's edits" {
  printf 'APP=1\n' > "$WORK/.env"

  worktree create feat/runtime-one
  printf 'EDITED=1\n' >> "$WORKTREES/feat-runtime-one/.env"
  worktree create feat/runtime-two

  assert [ ! -L "$WORKTREES/feat-runtime-two/.env" ]
  assert_equal "$(cat "$WORKTREES/feat-runtime-two/.env")" "APP=1"
}

@test "create: stays silent when the main checkout has no runtime state" {
  # Unlike a dependency dir, absent runtime state is not a defect: the project
  # simply does not keep any, and three warnings per worktree would be noise.
  worktree create feat/no-runtime

  assert_success
  refute_output --partial ".kube"
  refute_output --partial ".certs"
  refute_output --partial ".env"
  assert [ ! -e "$WORKTREES/feat-no-runtime/.kube" ]
  assert [ ! -e "$WORKTREES/feat-no-runtime/.env" ]
}

@test "create: --no-link skips the runtime state too" {
  printf 'APP=1\n' > "$WORK/.env"

  worktree create feat/no-runtime-link --no-link

  assert_success
  assert [ ! -e "$WORKTREES/feat-no-runtime-link/.env" ]
}

@test "create: --link replaces the dependency dirs, not the runtime state" {
  printf 'APP=1\n' > "$WORK/.env"
  mkdir -p "$WORK/lib"
  printf 'l\n' > "$WORK/lib/a.txt"

  worktree create feat/link-plus-runtime --link lib

  assert_success
  assert [ -f "$WORKTREES/feat-link-plus-runtime/.env" ]
  assert [ ! -L "$WORKTREES/feat-link-plus-runtime/.env" ]
  assert [ "$WORK/lib/a.txt" -ef "$WORKTREES/feat-link-plus-runtime/lib/a.txt" ]
  assert [ ! -e "$WORKTREES/feat-link-plus-runtime/vendor" ]
}

@test "create: leaves a runtime path already in the worktree untouched" {
  # A tracked file of the same name arrives with the checkout — it is not
  # replaced by a link to the main checkout's copy.
  printf 'TRACKED=yes\n' > "$WORK/.env"
  git -C "$WORK" add -f .env
  git -C "$WORK" commit -qm "track .env"
  git -C "$WORK" push -q origin main
  git -C "$WORK" fetch -q origin

  worktree create feat/runtime-exists

  assert_success
  assert_output --partial "WARN:"
  assert_output --partial ".env already exists in the worktree"
  assert [ ! -L "$WORKTREES/feat-runtime-exists/.env" ]
  assert_equal "$(cat "$WORKTREES/feat-runtime-exists/.env")" "TRACKED=yes"

  # No link was made, so nothing is ignored: the shared exclude stays clean.
  run bash -c "sed -n '/linked runtime state/,/<<< DEVBOT - linked runtime/p' '$WORK/.git/info/exclude'"
  refute_output --partial "/.env"
}

@test "create: a linked runtime path keeps git status clean and remove working" {
  # Locally this discriminates through .kube: git does not match a
  # `/`-terminated pattern against a symlink, so a directory-style ignore line
  # would leave .kube untracked and make `remove` refuse the worktree.
  mkdir -p "$WORK/.kube"
  printf 'c\n' > "$WORK/.kube/config"
  printf 'APP=1\n' > "$WORK/.env"

  worktree create feat/runtime-clean
  assert_success

  local wt="$WORKTREES/feat-runtime-clean"
  run bash -c "cd '$wt' && git status --porcelain"
  assert_success
  assert_output ""

  worktree remove feat/runtime-clean
  assert_success
}

@test "create: a later create keeps an earlier worktree's links ignored" {
  # The exclude file is the repository's, shared by every worktree. B must link
  # a SUBSET of A's links, or the pre-union code — which only rewrote the
  # section when it had linked something — would pass this test untouched.
  mkdir -p "$WORK/.kube" "$WORK/.certs"
  printf 'c\n' > "$WORK/.kube/config"
  printf 'pem\n' > "$WORK/.certs/tls.pem"
  worktree create feat/seq-a
  assert_success

  mv "$WORK/.kube" "$SANDBOX/kube-away"
  worktree create feat/seq-b
  assert_success
  assert [ -L "$WORKTREES/feat-seq-b/.certs" ]
  assert [ ! -e "$WORKTREES/feat-seq-b/.kube" ]

  run bash -c "cd '$WORKTREES/feat-seq-a' && git status --porcelain"
  assert_success
  assert_output ""

  worktree remove feat/seq-a
  assert_success
}

@test "create: a later --link keeps an earlier worktree's links ignored" {
  mkdir -p "$WORK/libs" "$WORK/extra"
  printf 'l\n' > "$WORK/libs/a.txt"
  printf 'e\n' > "$WORK/extra/a.txt"
  worktree create feat/dep-a --link libs
  assert_success

  worktree create feat/dep-b --link extra
  assert_success

  run bash -c "cd '$WORKTREES/feat-dep-a' && git status --porcelain"
  assert_success
  assert_output ""

  worktree remove feat/dep-a
  assert_success
}

@test "create: writes a runtime entry only for a path the project has" {
  # An unnecessary entry hides a root-level .env the developer adds later, in
  # the main checkout too: nothing removes it again. The fixture's project
  # config is its only runtime file, so it is the section's entire body.
  worktree create feat/no-runtime-ignore
  assert_success

  run bash -c "sed -n '/>>> DEVBOT - linked runtime state/,/<<< DEVBOT - linked runtime/p' '$WORK/.git/info/exclude'"
  assert_success
  assert_equal "${#lines[@]}" 3
  assert_line --index 0 '# >>> DEVBOT - linked runtime state'
  assert_line --index 1 '/.devbot.project.jsonc'
  assert_line --index 2 '# <<< DEVBOT - linked runtime state'
}

@test "create: the runtime ignore is anchored, so a nested .env stays visible" {
  # A bare `.env` pattern would ignore every .env at any depth, in the main
  # checkout too — silently hiding a real untracked file.
  mkdir -p "$WORK/frontend"
  printf 'X=1\n' > "$WORK/frontend/.env"
  printf 'APP=1\n' > "$WORK/.env"

  worktree create feat/nested-env
  assert_success

  assert [ -f "$WORKTREES/feat-nested-env/.env" ]
  run bash -c "cd '$WORK' && git status --porcelain"
  assert_success
  # An ignored frontend/.env would leave `frontend/` empty and unreported.
  assert_output --partial "?? frontend/"
  refute_output --partial "?? .env"
}

@test "create: takes over an exclude lock its owner abandoned" {
  # A lock left by a killed run must not wedge the tool forever.
  mkdir -p "$WORK/.kube"
  printf 'c\n' > "$WORK/.kube/config"
  printf '999.1\n' > "$WORK/.git/info/exclude.devbot-lock"

  worktree create feat/stale-lock

  assert_success
  assert [ -L "$WORKTREES/feat-stale-lock/.kube" ]
  assert [ ! -e "$WORK/.git/info/exclude.devbot-lock" ]
}

@test "create: never reclaims an exclude lock on a fresh stamp" {
  # The takeover window is what protects a live holder; a fresh stamp must be
  # waited for, never evicted, whatever the holder is doing.
  mkdir -p "$WORK/.kube"
  printf 'c\n' > "$WORK/.kube/config"
  printf '777.%s\n' "$(date +%s)" > "$WORK/.git/info/exclude.devbot-lock"
  ( sleep 1; rm -f "$WORK/.git/info/exclude.devbot-lock" ) &

  worktree create feat/fresh-lock

  assert_success
  assert [ ! -e "$WORK/.git/info/exclude.devbot-lock" ]
  run bash -c "cd '$WORKTREES/feat-fresh-lock' && git status --porcelain"
  assert_output ""
}

# ── enabled / workflow ───────────────────────────────────────────────────────

@test "enabled: reports true by default" {
  worktree enabled

  assert_success
  assert_output "true"
}

@test "enabled: defaults to the worktrees workflow when the key is unset" {
  printf '{ "devbot_dir": ".agents" }\n' > "$WORK/.devbot.project.jsonc"

  worktree enabled

  assert_success
  assert_output "true"
}

@test "enabled: reports an unknown workflow with a distinct status" {
  printf '{ "devbot_dir": ".agents", "workspace": { "workflow": "banana" } }\n' > "$WORK/.devbot.project.jsonc"

  worktree enabled

  # 2, not 1: callers must stop and ask instead of falling back to trunk.
  assert_failure 2
  assert_output --partial "unknown workflow 'banana'"
  refute_output --partial "false"
}

@test "enabled: the retired worktrees key is ignored" {
  # `devbot init` migrates it into workspace.workflow; a reader that honoured
  # it would let an un-migrated config keep a workflow nobody else reads.
  printf '{ "devbot_dir": ".agents", "worktrees": false }\n' > "$WORK/.devbot.project.jsonc"

  worktree enabled

  assert_success
  assert_output "true"
}

@test "enabled: a project's retired key is ignored in favour of the global workflow" {
  printf '{ "devbot_dir": ".agents", "worktrees": false }\n' > "$WORK/.devbot.project.jsonc"
  printf '{ "workspace": { "workflow": "trunk" } }\n' > "$SANDBOX/global.jsonc"
  export DEV_BOT_GLOBAL_CONFIG="$SANDBOX/global.jsonc"

  worktree enabled

  assert_failure
  assert_output "false"
}

@test "enabled: a retired key in the global config is ignored too" {
  printf '{ "devbot_dir": ".agents" }\n' > "$WORK/.devbot.project.jsonc"
  printf '{ "worktrees": false }\n' > "$SANDBOX/global.jsonc"
  export DEV_BOT_GLOBAL_CONFIG="$SANDBOX/global.jsonc"

  worktree enabled

  assert_success
  assert_output "true"
}

@test "enabled --project: reads the named project's setting from outside it" {
  run bash -c "cd '$SANDBOX' && bash '$SCRIPT' enabled --project '$WORK'"

  assert_success
  assert_output "true"
}

@test "enabled: reports false when the project follows the trunk workflow" {
  printf '{ "devbot_dir": ".agents", "workspace": { "workflow": "trunk" } }\n' > "$WORK/.devbot.project.jsonc"

  worktree enabled

  assert_failure
  assert_output "false"
}

@test "create: refuses when the project follows the trunk workflow" {
  printf '{ "devbot_dir": ".agents", "workspace": { "workflow": "trunk" } }\n' > "$WORK/.devbot.project.jsonc"

  worktree create feat/nope

  assert_failure
  assert_output --partial "FATAL:"
  assert_output --partial "trunk"
  assert [ ! -d "$WORKTREES/feat-nope" ]
}

@test "create: proceeds when the project selects the worktrees workflow" {
  printf '{ "devbot_dir": ".agents", "workspace": { "workflow": "worktrees" } }\n' > "$WORK/.devbot.project.jsonc"

  worktree create feat/yes

  assert_success
  assert [ -d "$WORKTREES/feat-yes" ]
}

# ── list ─────────────────────────────────────────────────────────────────────

@test "list: lists the module worktrees and excludes the main checkout" {
  worktree create feat/one
  worktree create feat/two

  worktree list

  assert_success
  assert_output --partial "$WORKTREES/feat-one feat/one"
  assert_output --partial "$WORKTREES/feat-two feat/two"
  refute_output --partial "$WORK main"
}

@test "list --project: lists the named project's worktrees from outside it" {
  worktree create feat/listed
  assert_success

  run bash -c "cd '$SANDBOX' && bash '$SCRIPT' list --project '$WORK'"

  assert_success
  assert_output --partial "$WORKTREES/feat-listed feat/listed"
}

@test "list: rejects an unknown option instead of ignoring it" {
  worktree list --verbose

  assert_failure
  assert_output --partial "unknown option '--verbose'"
}

# ── path ─────────────────────────────────────────────────────────────────────

@test "path: prints the registered worktree for a branch" {
  worktree create feat/known
  assert_success

  worktree path feat/known

  assert_success
  assert_output "$WORKTREES/feat-known"
}

@test "path: the directory is the branch slug, not the branch path" {
  worktree create feat/deep/nested
  assert_success

  worktree path feat/deep/nested

  assert_success
  assert_output "$WORKTREES/feat-deep-nested"
  assert [ ! -e "$WORKTREES/feat/deep/nested" ]
}

@test "path: reads the registration, so a worktree placed elsewhere is found" {
  git -C "$WORK" worktree add --quiet --no-track -b feat/elsewhere "$SANDBOX/elsewhere" origin/main

  worktree path feat/elsewhere

  assert_success
  assert_output "$SANDBOX/elsewhere"
}

@test "path --project: reads the named project's registration from outside it" {
  worktree create feat/from-outside --no-link
  assert_success

  run bash -c "cd '$SANDBOX' && bash '$SCRIPT' path feat/from-outside --project '$WORK'"

  assert_success
  assert_output "$WORKTREES/feat-from-outside"
}

@test "path: fails when no worktree is registered for the branch" {
  worktree path feat/missing

  assert_failure
  assert_output --partial "FATAL:"
  assert_output --partial "no worktree is registered"
}

@test "path: accepts a full ref and rejects a registration whose directory is gone" {
  worktree create feat/stale --no-link
  assert_success

  worktree path refs/heads/feat/stale
  assert_success
  assert_output "$WORKTREES/feat-stale"

  rm -rf "$WORKTREES/feat-stale"
  worktree path feat/stale

  assert_failure
  assert_output --partial "is registered but gone"
}

@test "path: returns the match among many registrations" {
  local i
  for i in $(seq 1 30); do
    git -C "$WORK" worktree add --quiet --no-track -b "feat/many-$i" "$WORKTREES/feat-many-$i" origin/main
  done

  worktree path feat/many-17

  assert_success
  assert_output "$WORKTREES/feat-many-17"
}

@test "path: refuses the main checkout's own branch" {
  worktree path main

  assert_failure
  assert_output --partial "no worktree is registered"
}

@test "path: rejects a registration whose directory is now another repository" {
  worktree create feat/replaced --no-link
  assert_success

  rm -rf "$WORKTREES/feat-replaced"
  git init -q "$WORKTREES/feat-replaced"

  worktree path feat/replaced

  assert_failure
  assert_output --partial "not a live worktree of"
  assert_output --partial "move it aside"
}

@test "path: rejects a path that now holds another branch's worktree" {
  worktree create feat/one --no-link
  worktree create feat/two --no-link
  assert_success
  mv "$WORKTREES/feat-one" "$SANDBOX/one-moved"
  mv "$WORKTREES/feat-two" "$WORKTREES/feat-one"

  worktree path feat/one

  assert_failure
  assert_output --partial "not a live worktree of"
}

@test "path: the recovery command stays executable for a root with spaces" {
  local spaced="$SANDBOX/space dir"
  git clone -q "$WORK" "$spaced"
  printf '{ "devbot_dir": ".agents", "workspace": { "workflow": "worktrees" } }\n' > "$spaced/.devbot.project.jsonc"
  run bash -c "cd '$spaced' && bash '$SCRIPT' create feat/spaced --no-link"
  assert_success
  mv "$spaced/.agents/worktrees/feat-spaced" "$SANDBOX/moved"

  run bash -c "cd '$spaced' && bash '$SCRIPT' path feat/spaced"

  assert_failure
  assert_output --partial "space\\ dir worktree prune"
}

@test "path: two positional args is fatal" {
  worktree path feat/one feat/two

  assert_failure
  assert_output --partial "FATAL:"
}

# ── push ─────────────────────────────────────────────────────────────────────

@test "push: pushes the worktree branch and sets its upstream" {
  worktree create feat/pushed
  assert_success

  local path="$WORKTREES/feat-pushed"
  printf 'work\n' > "$path/feature.txt"
  git -C "$path" add -A
  git -C "$path" commit -qm "feature work"
  local sha
  sha="$(git -C "$path" rev-parse HEAD)"

  worktree push feat/pushed

  assert_success
  assert_output --partial "pushed feat/pushed to origin/feat/pushed"
  assert_output --partial "next: open the pull request against main"
  assert_equal "$(git -C "$path" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}')" "origin/feat/pushed"
  assert_equal "$(git --git-dir="$ORIGIN" rev-parse refs/heads/feat/pushed)" "$sha"
}

@test "push: leaves the main checkout's branch untouched" {
  git -C "$WORK" switch -qc other

  worktree create feat/pushed-from-other
  assert_success

  local path="$WORKTREES/feat-pushed-from-other"
  printf 'work\n' > "$path/feature.txt"
  git -C "$path" add -A
  git -C "$path" commit -qm "feature work"

  worktree push feat/pushed-from-other

  assert_success
  assert_equal "$(git -C "$WORK" branch --show-current)" "other"
}

@test "push: pushes a worktree git registered outside <devbot_dir>" {
  git -C "$WORK" worktree add --quiet --no-track -b feat/elsewhere "$SANDBOX/elsewhere" origin/main
  local path="$SANDBOX/elsewhere"
  printf 'work\n' > "$path/feature.txt"
  git -C "$path" add -A
  git -C "$path" commit -qm "feature work"

  worktree push feat/elsewhere

  assert_success
  assert_equal "$(git -C "$path" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}')" "origin/feat/elsewhere"
}

@test "push: reports a stale registration instead of a bare push failure" {
  worktree create feat/stale-push --no-link
  assert_success
  rm -rf "$WORKTREES/feat-stale-push"

  worktree push feat/stale-push

  assert_failure
  assert_output --partial "is registered but gone"
  assert_output --partial "git -C $WORK worktree prune"
}

@test "push: refuses the default branch before looking for a worktree" {
  worktree push main

  assert_failure
  assert_output --partial "never push the default branch 'main'"
}

@test "push: fails when there is no worktree for the branch" {
  worktree push feat/missing

  assert_failure
  assert_output --partial "FATAL:"
}

@test "push --project: pushes the named project's worktree from outside it" {
  worktree create feat/away-push
  assert_success

  local path="$WORKTREES/feat-away-push"
  printf 'work\n' > "$path/feature.txt"
  git -C "$path" add -A
  git -C "$path" commit -qm "feature work"
  local sha
  sha="$(git -C "$path" rev-parse HEAD)"

  run bash -c "cd '$SANDBOX' && bash '$SCRIPT' push feat/away-push --project '$WORK'"

  assert_success
  assert_output --partial "pushed feat/away-push to origin/feat/away-push"
  assert_equal "$(git --git-dir="$ORIGIN" rev-parse refs/heads/feat/away-push)" "$sha"
}

@test "push: rejects an unknown option instead of treating it as a branch" {
  worktree push --force

  assert_failure
  assert_output --partial "unknown option '--force'"
}

# ── remove ───────────────────────────────────────────────────────────────────

@test "remove: copies the static-analysis cache back to the main checkout" {
  worktree create feat/cache-back --no-link
  assert_success
  mkdir -p "$WORKTREES/feat-cache-back/storage/cache/static_analysis/phpstan-tmp"
  printf 'warm-from-worktree\n' > "$WORKTREES/feat-cache-back/storage/cache/static_analysis/phpstan-tmp/cache_file"

  worktree remove feat/cache-back

  assert_success
  assert [ -f "$WORK/storage/cache/static_analysis/phpstan-tmp/cache_file" ]
}

@test "remove: a dirty worktree is not removed and the main cache is untouched" {
  worktree create feat/dirty --no-link
  assert_success
  mkdir -p "$WORK/storage/cache/static_analysis"
  printf 'sentinel\n' > "$WORK/storage/cache/static_analysis/sentinel"
  printf 'dirty\n' > "$WORKTREES/feat-dirty/file.txt"

  worktree remove feat/dirty

  assert_failure
  assert [ -d "$WORKTREES/feat-dirty" ]
  assert [ -f "$WORK/storage/cache/static_analysis/sentinel" ]
}

@test "remove: removes the worktree directory but keeps the branch" {
  worktree create feat/bye
  assert_success

  worktree remove feat/bye

  assert_success
  assert [ ! -d "$WORKTREES/feat-bye" ]
  run git -C "$WORK" show-ref --verify --quiet refs/heads/feat/bye
  assert_success
}

@test "remove: removes a worktree git registered outside <devbot_dir>" {
  git -C "$WORK" worktree add --quiet --no-track -b feat/elsewhere "$SANDBOX/elsewhere" origin/main

  worktree remove feat/elsewhere

  assert_success
  assert [ ! -d "$SANDBOX/elsewhere" ]
  run git -C "$WORK" show-ref --verify --quiet refs/heads/feat/elsewhere
  assert_success
}

@test "remove: reports a stale registration instead of a bare removal failure" {
  worktree create feat/stale-remove --no-link
  assert_success
  rm -rf "$WORKTREES/feat-stale-remove"

  worktree remove feat/stale-remove

  assert_failure
  assert_output --partial "is registered but gone"
  assert_output --partial "git -C $WORK worktree prune"
}

@test "remove: fails when there is no such worktree" {
  worktree remove feat/missing

  assert_failure
  assert_output --partial "FATAL:"
}

@test "remove --project: removes the named project's worktree from outside it" {
  worktree create feat/away-remove
  assert_success

  run bash -c "cd '$SANDBOX' && bash '$SCRIPT' remove feat/away-remove --project '$WORK'"

  assert_success
  assert [ ! -d "$WORKTREES/feat-away-remove" ]
  run git -C "$WORK" show-ref --verify --quiet refs/heads/feat/away-remove
  assert_success
}

@test "remove: rejects an unknown option instead of treating it as a branch" {
  worktree remove --force

  assert_failure
  assert_output --partial "unknown option '--force'"
}

# ── remove: the worktree's environment ───────────────────────────────────────
# `make up-worktree` boots a compose project scoped to the worktree, from the
# worktree's own .docker. Compose stamps every container with its project and
# the directory it ran in; volumes and networks carry only the project.

@test "remove: tears down this worktree's containers, volumes and networks" {
  worktree create feat/env --no-link
  assert_success
  wt="$WORKTREES/feat-env"

  export DOCKER_LOG="$SANDBOX/docker.log"
  # ours: compose ran from <worktree>/.docker
  printf 'c1\tfeat-env-work\t%s/.docker\n' "$wt" > "$SANDBOX/ps"
  # the same project name from another checkout — matched on the project alone it
  # would be ours, which is why both labels are required
  printf 'c2\tfeat-env-work\t%s/other/.docker\n' "$SANDBOX" >> "$SANDBOX/ps"
  # the main checkout's own stack, and a container compose did not start
  printf 'c3\twork\t%s/.docker\n' "$WORK" >> "$SANDBOX/ps"
  printf 'c4\t\t\n' >> "$SANDBOX/ps"
  export DOCKER_PS="$SANDBOX/ps"
  printf 'vol1\n' > "$SANDBOX/volumes"
  export DOCKER_VOLUMES="$SANDBOX/volumes"
  printf 'net1id net1\n' > "$SANDBOX/networks"
  export DOCKER_NETWORKS="$SANDBOX/networks"
  # What the tool reads off c1 before it stops it: the proof that vol1/net1 are
  # this worktree's, since their own labels name only the project.
  printf 'vol1 \n' > "$SANDBOX/inspect_mounts"
  export DOCKER_INSPECT_MOUNTS="$SANDBOX/inspect_mounts"
  printf 'net1 \n' > "$SANDBOX/inspect_networks"
  export DOCKER_INSPECT_NETWORKS="$SANDBOX/inspect_networks"

  worktree remove feat/env

  assert_success
  assert_output --partial "torn down 1 container(s), 1 volume(s), 1 network(s)"
  assert [ ! -d "$wt" ]
  run cat "$DOCKER_LOG"
  assert_line --partial "stop -t 10 c1"
  assert_line --partial "rm -v -f c1"
  assert_line --partial "volume rm vol1"
  assert_line --partial "network rm net1id"
  refute_line --partial "c2"
  refute_line --partial "c4"
}

@test "remove: keeps a volume another container still mounts" {
  worktree create feat/keep-vol --no-link
  assert_success
  wt="$WORKTREES/feat-keep-vol"

  export DOCKER_LOG="$SANDBOX/docker.log"
  printf 'c1\tfeat-keep-vol-work\t%s/.docker\n' "$wt" > "$SANDBOX/ps"
  export DOCKER_PS="$SANDBOX/ps"
  printf 'vol1\n' > "$SANDBOX/volumes"
  export DOCKER_VOLUMES="$SANDBOX/volumes"
  # c1 used vol1, but a container outside the removed set still mounts it: the
  # project label is shared, so an in-use volume is never taken.
  printf 'vol1 \n' > "$SANDBOX/inspect_mounts"
  export DOCKER_INSPECT_MOUNTS="$SANDBOX/inspect_mounts"
  printf 'someone-elses-container\n' > "$SANDBOX/volume_mounters"
  export DOCKER_VOLUME_MOUNTERS="$SANDBOX/volume_mounters"

  worktree remove feat/keep-vol

  assert_success
  assert_output --partial "kept volume vol1"
  run cat "$DOCKER_LOG"
  refute_line --partial "volume rm vol1"
}

@test "remove: keeps a labelled volume and network no container of this worktree used" {
  worktree create feat/keep-unowned --no-link
  assert_success
  wt="$WORKTREES/feat-keep-unowned"

  export DOCKER_LOG="$SANDBOX/docker.log"
  printf 'c1\tfeat-keep-unowned-work\t%s/.docker\n' "$wt" > "$SANDBOX/ps"
  export DOCKER_PS="$SANDBOX/ps"
  printf 'other-vol\n' > "$SANDBOX/volumes"
  export DOCKER_VOLUMES="$SANDBOX/volumes"
  printf 'other-net-id other-net\n' > "$SANDBOX/networks"
  export DOCKER_NETWORKS="$SANDBOX/networks"
  # c1 used neither: the label alone cannot prove they are this worktree's, so
  # a stale sibling's resources are never reached.
  printf 'mine \n' > "$SANDBOX/inspect_mounts"
  export DOCKER_INSPECT_MOUNTS="$SANDBOX/inspect_mounts"
  printf 'mynet \n' > "$SANDBOX/inspect_networks"
  export DOCKER_INSPECT_NETWORKS="$SANDBOX/inspect_networks"

  worktree remove feat/keep-unowned

  assert_success
  assert_output --partial "kept volume other-vol — no container of this worktree used it"
  assert_output --partial "kept network other-net — no container of this worktree was attached"
  run cat "$DOCKER_LOG"
  refute_line --partial "volume rm other-vol"
  refute_line --partial "network rm other-net-id"
}

@test "remove: keeps a volume when the daemon cannot be asked who mounts it" {
  worktree create feat/ask-failed --no-link
  assert_success
  wt="$WORKTREES/feat-ask-failed"

  export DOCKER_LOG="$SANDBOX/docker.log"
  printf 'c1\tfeat-ask-failed-work\t%s/.docker\n' "$wt" > "$SANDBOX/ps"
  export DOCKER_PS="$SANDBOX/ps"
  printf 'vol1\n' > "$SANDBOX/volumes"
  export DOCKER_VOLUMES="$SANDBOX/volumes"
  printf 'vol1 \n' > "$SANDBOX/inspect_mounts"
  export DOCKER_INSPECT_MOUNTS="$SANDBOX/inspect_mounts"
  # The discovery answered; the in-use query then failed. A failed query is not
  # proof that the volume is free.
  export DOCKER_VOLUME_QUERY_FAIL=1

  worktree remove feat/ask-failed

  assert_success
  assert_output --partial "kept volume vol1 — could not ask the daemon who mounts it"
  run cat "$DOCKER_LOG"
  refute_line --partial "volume rm vol1"
}

@test "remove: a dirty worktree keeps its environment" {
  worktree create feat/env-dirty --no-link
  assert_success
  printf 'dirty\n' > "$WORKTREES/feat-env-dirty/file.txt"
  export DOCKER_LOG="$SANDBOX/docker.log"
  printf 'c1\tfeat-env-dirty-work\t%s/.docker\n' "$WORKTREES/feat-env-dirty" > "$SANDBOX/ps"
  export DOCKER_PS="$SANDBOX/ps"

  worktree remove feat/env-dirty

  assert_failure
  assert [ -d "$WORKTREES/feat-env-dirty" ]
  run cat "$DOCKER_LOG"
  refute_line --partial "stop -t 10 c1"
}

@test "remove: proceeds when docker is not answering" {
  worktree create feat/env-down --no-link
  assert_success
  export DOCKER_PS_FAIL=1

  worktree remove feat/env-down

  assert_success
  assert_output --partial "docker is not answering"
  assert [ ! -d "$WORKTREES/feat-env-down" ]
}

@test "remove: proceeds when docker is not installed" {
  worktree create feat/env-nodocker --no-link
  assert_success

  # A PATH carrying what the tool needs but no docker at all: the sandbox stub
  # cannot express "absent", only "failing".
  mkdir -p "$SANDBOX/nodocker"
  for tool in bash git awk sed cp mkdir mktemp rm mv ln cat grep head dirname basename readlink wc tr sort uniq python3 env date; do
    if command -v "$tool" >/dev/null 2>&1; then
      ln -s "$(command -v "$tool")" "$SANDBOX/nodocker/$tool"
    fi
  done

  run env PATH="$SANDBOX/nodocker" bash -c "cd '$WORK' && bash '$SCRIPT' remove feat/env-nodocker"

  assert_success
  assert_output --partial "docker is not installed"
  assert [ ! -d "$WORKTREES/feat-env-nodocker" ]
}

@test "remove --keep-env: leaves the environment running" {
  worktree create feat/env-kept --no-link
  assert_success
  export DOCKER_LOG="$SANDBOX/docker.log"
  printf 'c1\tfeat-env-kept-work\t%s/.docker\n' "$WORKTREES/feat-env-kept" > "$SANDBOX/ps"
  export DOCKER_PS="$SANDBOX/ps"

  worktree remove feat/env-kept --keep-env

  assert_success
  assert_output --partial "kept the environment"
  run cat "$DOCKER_LOG"
  refute_line --partial "stop -t 10 c1"
  assert [ ! -d "$WORKTREES/feat-env-kept" ]
}

# ── codebase index priming ───────────────────────────────────────────────────
# A fresh worktree has no code index. Creating one primes it in the background
# through the codebase-index facade — the facade owns the engine choice, so this
# only has to prove the call is made with the new worktree, not how it is served.

@test "create: primes the new worktree's code index through the facade" {
  local fake_root="${SANDBOX}/devbot-root"
  mkdir -p "${fake_root}/src/agentic/codebase-index/tools"
  cat > "${fake_root}/src/agentic/codebase-index/tools/codebase-index.py" <<'PY'
import os, pathlib, sys
args = sys.argv[1:]
pathlib.Path(os.environ["PRIME_MARKER"]).write_text(
    args[0] + " " + args[args.index("--project") + 1]
)
PY
  export PRIME_MARKER="${SANDBOX}/prime-marker"
  : > "${PRIME_MARKER}"

  run bash -c "cd '$WORK' && DEV_BOT_ROOT='${fake_root}' bash '$SCRIPT' create feat/prime --no-link"
  assert_success
  local path="${output}"

  # The prime is detached: wait for the marker, never assume a speed.
  local i
  for i in $(seq 1 120); do
    [ -s "${PRIME_MARKER}" ] && break
    sleep 0.05
  done
  [ -s "${PRIME_MARKER}" ] || {
    echo "the facade was never invoked" >&2
    return 1
  }
  assert_equal "$(cat "${PRIME_MARKER}")" "reindex-codebase ${path}"
}

@test "create: a missing facade module is not an error" {
  run bash -c "cd '$WORK' && DEV_BOT_ROOT='${SANDBOX}/absent-root' bash '$SCRIPT' create feat/no-facade --no-link"
  assert_success
  [ -d "${output}" ]
}

# ── branch-fallback-worktrees: checkout-state / start ────────────────────────

# Fake gh: prints GH_STUB_PR_COUNT, or for --state
# merged GH_STUB_MERGED_OID; GH_STUB_FAIL=1 fails.
fallback_setup() {
  printf '{ "devbot_dir": ".agents", "workspace": { "workflow": "branch-fallback-worktrees" } }\n' \
    > "$WORK/.devbot.project.jsonc"
  git -C "$WORK" branch -q --set-upstream-to=origin/main main
  mkdir -p "$SANDBOX/bin"
  cat > "$SANDBOX/bin/gh" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$GH_STUB_LOG"
[[ "${GH_STUB_FAIL:-0}" == "1" ]] && { echo "gh: token expired" >&2; exit 1; }
case "$*" in
  *"--state merged"*) printf '%s\n' "${GH_STUB_MERGED_OID:-}" ;;
  *) printf '%s\n' "${GH_STUB_PR_COUNT:-0}" ;;
esac
SH
  chmod +x "$SANDBOX/bin/gh"
  export PATH="$SANDBOX/bin:$PATH"
  export GH_STUB_LOG="$SANDBOX/gh.log"
  : > "$GH_STUB_LOG"
}

# A pushed feature branch with an upstream, left checked out.
pushed_feature() {
  git -C "$WORK" checkout -q -b "$1"
  printf '%s\n' "$1" >> "$WORK/file.txt"
  git -C "$WORK" commit -qam "$1"
  git -C "$WORK" push -q -u origin "$1"
}

# A reviewer pushes a commit to origin/<branch>.
peer_commit() {
  [ -d "$SANDBOX/peer" ] || git clone -q "$ORIGIN" "$SANDBOX/peer"
  git -C "$SANDBOX/peer" fetch -q origin
  git -C "$SANDBOX/peer" checkout -q -B "$1" "origin/$1"
  git -C "$SANDBOX/peer" -c user.email=p@p -c user.name=P -c commit.gpgsign=false \
    commit -q --allow-empty -m "review fix on $1"
  git -C "$SANDBOX/peer" push -q origin "$1"
}

# Someone else lands a commit on origin/main.
remote_commit() {
  git clone -q "$ORIGIN" "$SANDBOX/other"
  git -C "$SANDBOX/other" -c user.email=o@o -c user.name=O -c commit.gpgsign=false \
    commit -q --allow-empty -m "elsewhere"
  git -C "$SANDBOX/other" push -q origin main
}

@test "checkout-state: free on a clean, pushed default branch without asking gh" {
  fallback_setup
  export GH_STUB_FAIL=1

  worktree checkout-state

  assert_success
  assert_output "free"
  assert_equal "$(cat "$GH_STUB_LOG")" ""
}

@test "checkout-state: uncommitted changes make it busy, on any branch" {
  fallback_setup
  printf 'wip\n' >> "$WORK/file.txt"

  worktree checkout-state

  assert_failure 3
  assert_line --index 0 "busy"
  assert_output --partial "uncommitted changes"
}

@test "checkout-state: an untracked file makes it busy" {
  fallback_setup
  printf 'new\n' > "$WORK/new.txt"

  worktree checkout-state

  assert_failure 3
  assert_output --partial "uncommitted changes"
}

@test "checkout-state: an untracked file is busy even when status hides untracked files" {
  fallback_setup
  git -C "$WORK" config status.showUntrackedFiles no
  printf 'new\n' > "$WORK/hidden.txt"

  worktree checkout-state

  assert_failure 3
  assert_output --partial "uncommitted changes"
}

@test "checkout-state: a deleted remote branch is pruned, so an unmerged one is busy" {
  fallback_setup
  pushed_feature feat/closed
  git -C "$ORIGIN" branch -q -D feat/closed
  export GH_STUB_PR_COUNT=1

  worktree checkout-state

  assert_failure 3
  assert_output --partial "upstream gone for feat/closed"
}

@test "start: releases its lock, and takes over a stale one" {
  fallback_setup
  local lock
  lock="$(git -C "$WORK" rev-parse --absolute-git-dir)/devbot-start.devbot-lock"
  printf '999999.1\n' > "$lock"

  worktree start feat/task

  assert_success
  assert [ ! -e "$lock" ]
}

@test "start: waits on a live owner's lock even past a minute" {
  fallback_setup
  local lock owner began
  lock="$(git -C "$WORK" rev-parse --absolute-git-dir)/devbot-start.devbot-lock"
  sleep 30 &
  owner=$!
  printf '%s.%s\n' "$owner" "$(($(date +%s) - 61))" > "$lock"
  ( sleep 2; rm -f "$lock" ) &
  began="$(date +%s)"

  worktree start feat/task

  kill "$owner" 2>/dev/null || true
  assert_success
  [ $(($(date +%s) - began)) -ge 2 ]
}

@test "start: takes over a dead owner's lock after a minute" {
  fallback_setup
  local lock dead began
  lock="$(git -C "$WORK" rev-parse --absolute-git-dir)/devbot-start.devbot-lock"
  sleep 0 &
  dead=$!
  wait "$dead"
  printf '%s.%s\n' "$dead" "$(($(date +%s) - 61))" > "$lock"
  began="$(date +%s)"

  worktree start feat/task

  assert_success
  [ $(($(date +%s) - began)) -lt 30 ]
}

@test "start: a busy refusal releases its lock" {
  fallback_setup
  printf 'wip\n' >> "$WORK/file.txt"

  worktree start feat/task

  assert_failure 3
  assert [ ! -e "$(git -C "$WORK" rev-parse --absolute-git-dir)/devbot-start.devbot-lock" ]
}

@test "checkout-state: a status that cannot be read is busy" {
  fallback_setup
  printf 'junk' > "$(git -C "$WORK" rev-parse --absolute-git-dir)/index"

  worktree checkout-state

  assert_failure 3
  assert_output --partial "could not read the checkout's status"
}

@test "checkout-state: a gh failure on a gone upstream says so" {
  fallback_setup
  pushed_feature feat/gone-gh
  git -C "$ORIGIN" branch -q -D feat/gone-gh
  export GH_STUB_FAIL=1

  worktree checkout-state

  assert_failure 3
  assert_output --partial "could not check for a merged pull request on feat/gone-gh"
}

@test "start: a second start finds the first one's new branch busy" {
  fallback_setup
  worktree start feat/first
  assert_success

  worktree start feat/second

  assert_failure 3
  assert_output --partial "no upstream for feat/first"
  assert_equal "$(git -C "$WORK" branch --show-current)" "feat/first"
}

@test "checkout-state: unpushed commits make it busy" {
  fallback_setup
  git -C "$WORK" commit -q --allow-empty -m "local only"

  worktree checkout-state

  assert_failure 3
  assert_output --partial "unpushed commits"
}

@test "checkout-state: a feature branch with no upstream is busy" {
  fallback_setup
  git -C "$WORK" checkout -q -b feat/local
  export GH_STUB_PR_COUNT=1

  worktree checkout-state

  assert_failure 3
  assert_output --partial "no upstream"
}

@test "checkout-state: a pushed feature branch without a pull request is busy" {
  fallback_setup
  pushed_feature feat/no-pr
  export GH_STUB_PR_COUNT=0

  worktree checkout-state

  assert_failure 3
  assert_output --partial "no pull request"
}

@test "checkout-state: a pushed feature branch with a pull request in any state is free" {
  fallback_setup
  pushed_feature feat/has-pr
  export GH_STUB_PR_COUNT=1

  worktree checkout-state

  assert_success
  assert_output "free"
  run grep -c -- "--head feat/has-pr --state all" "$GH_STUB_LOG"
  assert_output "1"
}

@test "checkout-state: a failed pull request lookup counts as busy" {
  fallback_setup
  pushed_feature feat/gh-down
  export GH_STUB_FAIL=1

  worktree checkout-state

  assert_failure 3
  assert_output --partial "could not check"
}

@test "start: on a free checkout, pulls the default branch and cuts the task branch from it" {
  fallback_setup
  remote_commit

  worktree start feat/task

  assert_success
  assert_equal "$(git -C "$WORK" branch --show-current)" "feat/task"
  assert_equal "$(git -C "$WORK" rev-parse feat/task)" "$(git -C "$WORK" rev-parse origin/main)"
  assert_equal "$(git -C "$WORK" rev-parse main)" "$(git -C "$WORK" rev-parse origin/main)"
}

@test "start: from a feature branch with a pull request, switches back to the default branch first" {
  fallback_setup
  pushed_feature feat/done
  export GH_STUB_PR_COUNT=1

  worktree start feat/next

  assert_success
  assert_equal "$(git -C "$WORK" branch --show-current)" "feat/next"
  assert_equal "$(git -C "$WORK" rev-parse feat/next)" "$(git -C "$WORK" rev-parse origin/main)"
}

@test "start: refuses a busy checkout and leaves it untouched" {
  fallback_setup
  printf 'wip\n' >> "$WORK/file.txt"

  worktree start feat/task

  assert_failure 3
  assert_output --partial "uncommitted changes"
  assert_equal "$(git -C "$WORK" branch --show-current)" "main"
  run git -C "$WORK" rev-parse --verify --quiet refs/heads/feat/task
  assert_failure
}

@test "start: unpushed commits on the local default branch stop it before switching" {
  fallback_setup
  git -C "$WORK" commit -q --allow-empty -m "stranded on local main"
  pushed_feature feat/elsewhere
  export GH_STUB_PR_COUNT=1
  remote_commit

  worktree start feat/task

  assert_failure 3
  assert_output --partial "unpushed commits on main (1)"
  assert_equal "$(git -C "$WORK" branch --show-current)" "feat/elsewhere"
  run git -C "$WORK" rev-parse --verify --quiet refs/heads/feat/task
  assert_failure
}

@test "checkout-state: unpushed commits on the local default branch make a feature branch busy" {
  fallback_setup
  git -C "$WORK" commit -q --allow-empty -m "stranded on local main"
  pushed_feature feat/has-pr
  export GH_STUB_PR_COUNT=1

  worktree checkout-state

  assert_failure 3
  assert_output --partial "unpushed commits on main (1)"
}

@test "checkout-state: a merged branch whose remote ref is gone is free" {
  fallback_setup
  pushed_feature feat/landed
  git -C "$ORIGIN" branch -q -D feat/landed
  git -C "$WORK" fetch -q --prune origin
  export GH_STUB_MERGED_OID="$(git -C "$WORK" rev-parse HEAD)"

  worktree checkout-state

  assert_success
  assert_output "free"
}

@test "checkout-state: a gone upstream without a merged pull request at HEAD is busy" {
  fallback_setup
  pushed_feature feat/vanished
  git -C "$ORIGIN" branch -q -D feat/vanished
  git -C "$WORK" fetch -q --prune origin
  export GH_STUB_MERGED_OID="0000000000000000000000000000000000000000"

  worktree checkout-state

  assert_failure 3
  assert_output --partial "upstream gone for feat/vanished"
}

@test "checkout-state: a feature branch with no upstream does not ask gh" {
  fallback_setup
  git -C "$WORK" checkout -q -b feat/local

  worktree checkout-state

  assert_failure 3
  assert_equal "$(cat "$GH_STUB_LOG")" ""
}

@test "checkout-state: a detached HEAD is busy and named as such" {
  fallback_setup
  git -C "$WORK" checkout -q --detach

  worktree checkout-state

  assert_failure 3
  assert_line "branch: (detached HEAD)"
  assert_output --partial "reason: detached HEAD"
}

@test "checkout-state: a failed fetch is busy" {
  fallback_setup
  git -C "$WORK" remote set-url origin "$SANDBOX/no-such-remote"

  worktree checkout-state

  assert_failure 3
  assert_output --partial "could not fetch origin"
}

@test "checkout-state: the default branch without an upstream is free while origin has it" {
  fallback_setup
  git -C "$WORK" branch -q --unset-upstream main

  worktree checkout-state

  assert_success
  assert_output "free"
}

@test "checkout-state: a non-numeric pull request lookup counts as busy" {
  fallback_setup
  pushed_feature feat/garbled
  export GH_STUB_PR_COUNT="not json"

  worktree checkout-state

  assert_failure 3
  assert_output --partial "could not check for a pull request"
}

@test "checkout-state and start: refuse a polyrepo root" {
  fallback_setup
  printf '{ "devbot_dir": ".agents", "workspace": { "type": "polyrepo", "workflow": "branch-fallback-worktrees" } }\n' \
    > "$WORK/.devbot.project.jsonc"

  worktree checkout-state
  assert_failure 1
  assert_output --partial "polyrepo"

  worktree start feat/task
  assert_failure 1
  assert_output --partial "polyrepo"
}

@test "start: refuses an invalid, an existing and the default branch name" {
  fallback_setup
  git -C "$WORK" branch -q feat/exists

  worktree start "bad..name"
  assert_failure 1
  assert_output --partial "not a valid branch name"

  worktree start feat/exists
  assert_failure 1
  assert_output --partial "already exists"

  worktree start main
  assert_failure 1
  assert_output --partial "already exists"
}

@test "start: refuses outside the branch-fallback-worktrees workflow" {
  fallback_setup
  printf '{ "devbot_dir": ".agents", "workspace": { "workflow": "worktrees" } }\n' > "$WORK/.devbot.project.jsonc"

  worktree start feat/task

  assert_failure
  assert_output --partial "branch-fallback-worktrees"
  assert_equal "$(git -C "$WORK" branch --show-current)" "main"
}

@test "push: under branch-fallback-worktrees, publishes the task branch from the main checkout" {
  fallback_setup
  worktree start feat/task
  git -C "$WORK" commit -q --allow-empty -m "task work"

  worktree push feat/task

  assert_success
  assert_equal "$(git -C "$ORIGIN" rev-parse feat/task)" "$(git -C "$WORK" rev-parse feat/task)"
  assert_equal "$(git -C "$WORK" rev-parse --abbrev-ref 'feat/task@{u}')" "origin/feat/task"
}

@test "push: under branch-fallback-worktrees, refuses the default branch" {
  fallback_setup

  worktree push main

  assert_failure 1
  assert_output --partial "never push the default branch"
}

@test "push: outside branch-fallback-worktrees, still requires a registered worktree" {
  fallback_setup
  printf '{ "devbot_dir": ".agents", "workspace": { "workflow": "worktrees" } }\n' > "$WORK/.devbot.project.jsonc"
  git -C "$WORK" checkout -q -b feat/in-main

  worktree push feat/in-main

  assert_failure 1
  assert_output --partial "no worktree is registered"
}

@test "resume: on a free checkout, switches to the task branch and fast-forwards it" {
  fallback_setup
  pushed_feature feat/a
  peer_commit feat/a
  git -C "$WORK" checkout -q main
  export GH_STUB_PR_COUNT=1

  worktree resume feat/a

  assert_success
  assert_output "$(git -C "$WORK" rev-parse --show-toplevel)"
  assert_equal "$(git -C "$WORK" branch --show-current)" "feat/a"
  assert_equal "$(git -C "$WORK" rev-parse HEAD)" "$(git -C "$WORK" rev-parse origin/feat/a)"
}

@test "resume: from another task's pushed branch with a pull request" {
  fallback_setup
  pushed_feature feat/a
  git -C "$WORK" checkout -q main
  pushed_feature feat/b
  export GH_STUB_PR_COUNT=1

  worktree resume feat/a

  assert_success
  assert_equal "$(git -C "$WORK" branch --show-current)" "feat/a"
}

@test "resume: refuses a busy checkout and leaves it untouched" {
  fallback_setup
  pushed_feature feat/a
  git -C "$WORK" checkout -q -b feat/b main
  export GH_STUB_PR_COUNT=1

  worktree resume feat/a

  assert_failure 3
  assert_output --partial "no upstream for feat/b"
  assert_equal "$(git -C "$WORK" branch --show-current)" "feat/b"
  assert [ ! -e "$(git -C "$WORK" rev-parse --absolute-git-dir)/devbot-start.devbot-lock" ]
}

@test "resume: prints where the branch is already checked out" {
  fallback_setup
  pushed_feature feat/here

  worktree resume feat/here

  assert_success
  assert_output "$(git -C "$WORK" rev-parse --show-toplevel)"
}

@test "resume: creates a tracking branch when only origin has it" {
  fallback_setup
  pushed_feature feat/remote-only
  git -C "$WORK" checkout -q main
  git -C "$WORK" branch -q -D feat/remote-only
  export GH_STUB_PR_COUNT=1

  worktree resume feat/remote-only

  assert_success
  assert_equal "$(git -C "$WORK" branch --show-current)" "feat/remote-only"
  assert_equal "$(git -C "$WORK" rev-parse --abbrev-ref 'feat/remote-only@{u}')" "origin/feat/remote-only"
}

@test "resume: refuses a missing branch, the default branch and other workflows" {
  fallback_setup

  worktree resume feat/nowhere
  assert_failure 1
  assert_output --partial "otherwise start it"

  worktree resume main
  assert_failure 1
  assert_output --partial "default branch"

  printf '{ "devbot_dir": ".agents", "workspace": { "workflow": "worktrees" } }\n' > "$WORK/.devbot.project.jsonc"
  worktree resume feat/nowhere
  assert_failure 1
  assert_output --partial "branch-fallback-worktrees"
}

@test "resume: a busy checkout still fast-forwards the branch for create --existing" {
  fallback_setup
  pushed_feature feat/a
  peer_commit feat/a
  git -C "$WORK" checkout -q -b feat/b main
  export GH_STUB_PR_COUNT=1

  worktree resume feat/a

  assert_failure 3
  assert_equal "$(git -C "$WORK" rev-parse feat/a)" "$(git -C "$WORK" rev-parse origin/feat/a)"

  worktree create feat/a --existing --no-link
  assert_success
  assert_equal "$(git -C "$WORKTREES/feat-a" rev-parse HEAD)" "$(git -C "$WORK" rev-parse origin/feat/a)"
}

@test "resume: never moves a branch a rebase holds in another worktree" {
  fallback_setup
  pushed_feature feat/a
  git -C "$WORK" checkout -q main
  worktree create feat/a --existing --no-link
  assert_success
  GIT_SEQUENCE_EDITOR=: git -C "$WORKTREES/feat-a" -c user.email=t@t -c user.name=T \
    rebase -q -x false HEAD~1 >/dev/null 2>&1 || true
  peer_commit feat/a
  local before
  before="$(git -C "$WORK" rev-parse refs/heads/feat/a)"
  export GH_STUB_PR_COUNT=1

  worktree resume feat/a

  assert_failure 1
  assert_output --partial "could not fast-forward"
  assert_output --partial "checked out at"
  assert_equal "$(git -C "$WORK" rev-parse refs/heads/feat/a)" "$before"
}

@test "resume: names a branch pushed without an upstream" {
  fallback_setup
  git -C "$WORK" checkout -q -b feat/no-u
  git -C "$WORK" push -q origin feat/no-u
  git -C "$WORK" checkout -q main

  worktree resume feat/no-u

  assert_failure 1
  assert_output --partial "pushed without an upstream"
  assert_output --partial "git branch -u origin/feat/no-u feat/no-u"
}

@test "resume: refuses a diverged branch, leaves the checkout and frees the lock" {
  fallback_setup
  pushed_feature feat/a
  git -C "$WORK" commit -q --allow-empty -m "local only on feat/a"
  peer_commit feat/a
  git -C "$WORK" checkout -q main
  export GH_STUB_PR_COUNT=1

  worktree resume feat/a

  assert_failure 1
  assert_output --partial "diverged"
  assert_equal "$(git -C "$WORK" branch --show-current)" "main"
  assert [ ! -e "$(git -C "$WORK" rev-parse --absolute-git-dir)/devbot-start.devbot-lock" ]
}

@test "resume: refuses a branch whose upstream is gone or missing" {
  fallback_setup
  pushed_feature feat/merged
  git -C "$WORK" checkout -q main
  git -C "$ORIGIN" branch -q -D feat/merged
  git -C "$WORK" branch -q feat/never-pushed

  worktree resume feat/merged
  assert_failure 1
  assert_output --partial "upstream is gone"

  worktree resume feat/never-pushed
  assert_failure 1
  assert_output --partial "no upstream"
}

@test "resume: prints a linked worktree that already has the branch" {
  fallback_setup
  worktree create feat/wt --no-link
  assert_success

  worktree resume feat/wt

  assert_success
  assert_output --partial "/feat-wt"
}

@test "resume: refuses a polyrepo root" {
  fallback_setup
  printf '{ "devbot_dir": ".agents", "workspace": { "type": "polyrepo", "workflow": "branch-fallback-worktrees" } }\n' \
    > "$WORK/.devbot.project.jsonc"

  worktree resume feat/a

  assert_failure 1
  assert_output --partial "polyrepo"
}

@test "create --existing: refuses the branch the main checkout has out" {
  fallback_setup
  git -C "$WORK" checkout -q -b feat/here

  worktree create feat/here --existing --no-link

  assert_failure 1
  assert_output --partial "continue there"
}

@test "resume: refuses a git older than 2.35" {
  fallback_setup
  local real
  real="$(command -v git)"
  cat > "$SANDBOX/bin/git" <<SH
#!/usr/bin/env bash
[[ "\$1" == "--version" ]] && { echo "git version 2.30.1"; exit 0; }
exec "$real" "\$@"
SH
  chmod +x "$SANDBOX/bin/git"

  worktree resume feat/a

  assert_failure 1
  assert_output --partial "needs git >= 2.35"
}

@test "create --existing: opens a worktree on an existing task branch" {
  fallback_setup
  pushed_feature feat/a
  git -C "$WORK" checkout -q -b feat/b main

  worktree create feat/a --existing --no-link

  assert_success
  assert [ -d "$WORKTREES/feat-a" ]
  assert_equal "$(git -C "$WORKTREES/feat-a" branch --show-current)" "feat/a"
  assert_equal "$(git -C "$WORKTREES/feat-a" rev-parse HEAD)" "$(git -C "$WORK" rev-parse origin/feat/a)"
}

@test "create --existing: refuses a missing branch and --base" {
  fallback_setup

  worktree create feat/none --existing --no-link
  assert_failure 1
  assert_output --partial "run resume first"

  git -C "$WORK" branch -q feat/x
  worktree create feat/x --existing --base origin/main --no-link
  assert_failure 1
  assert_output --partial "drop --base"
}

@test "create --existing: refuses the default branch" {
  fallback_setup
  git -C "$WORK" checkout -q -b feat/b

  worktree create main --existing --no-link

  assert_failure 1
  assert_output --partial "default branch"
}

@test "push: refuses the default branch from a linked worktree too" {
  fallback_setup
  git -C "$WORK" checkout -q -b feat/b
  git -C "$WORK" worktree add -q "$SANDBOX/main-wt" main

  worktree push main

  assert_failure 1
  assert_output --partial "never push the default branch"
}

@test "checkout-state: the default branch is judged against origin, not its own upstream" {
  fallback_setup
  git -C "$WORK" remote add upstream "$ORIGIN"
  git -C "$WORK" commit -q --allow-empty -m "only on upstream"
  git -C "$WORK" push -q upstream HEAD:refs/heads/side
  git -C "$WORK" fetch -q upstream
  git -C "$WORK" branch -q --set-upstream-to=upstream/side main

  worktree checkout-state

  assert_failure 3
  assert_output --partial "unpushed commits on main (1)"
}

@test "resume: reports a stale registration instead of a missing path" {
  fallback_setup
  worktree create feat/stale --no-link
  assert_success
  mv "$WORKTREES/feat-stale" "$SANDBOX/moved-away"

  worktree resume feat/stale

  assert_failure 1
  assert_output --partial "registered but gone"
}

@test "enabled: reports fallback under the branch-fallback-worktrees workflow" {
  fallback_setup

  worktree enabled

  # Exit 0 but not `true`: start in the main
  # checkout; a worktree only when busy.
  assert_success
  assert_output "fallback"
}

@test "create: is allowed under the branch-fallback-worktrees workflow" {
  fallback_setup

  worktree create feat/parallel --no-link

  assert_success
  assert [ -d "$WORKTREES/feat-parallel" ]
  assert_equal "$(git -C "$WORKTREES/feat-parallel" branch --show-current)" "feat/parallel"
}

@test "git-worktrees skill: branch-fallback-worktrees starts in the main checkout and asks when busy" {
  local flat="$BATS_TEST_TMPDIR/git-worktrees-flat.md"
  tr '\n' ' ' < "$MODULE_DIR/skills/git-worktrees/SKILL.md" | tr -s ' ' > "$flat"

  local phrase
  for phrase in \
    '### Branch-fallback-worktrees' \
    'worktree.sh" start <branch>' \
    'Should I open a new worktree for this task?' \
    'Never commit, stash, discard or switch away the work that made it busy' \
    'still names your task branch; if it does not, stop and ask' \
    'Run `checkout-state` in every repository the task touches' \
    'publishes it from the main checkout' \
    'any other exit is a failure to report, never a free checkout' \
    'run `worktree.sh resume <branch> "${project[@]}"` instead of' \
    'yes runs `worktree.sh create <branch> --existing "${project[@]}"`'; do
    run grep -qF -- "$phrase" "$flat"
    assert_success
  done
}
