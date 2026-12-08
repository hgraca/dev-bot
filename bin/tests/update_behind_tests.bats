#!/usr/bin/env bats
# =============================================================================
# bin/tests/update_behind_tests.bats
# bin/update.sh — Path A: strictly behind the newest release.
# Covers the detach-jump, the dirty-tree stash/pop round trip, the release
# recording + global-config reconciliation that follows a jump, the --auto
# variant, and shallow (--depth 1) installs that are behind.
#
# Fixtures live in update_helpers.bash.
# =============================================================================

load update_helpers

setup_file() { _update_file_setup; }
setup() { _update_setup; }
teardown() { _update_teardown; }

# ── Path A: strictly behind -> detach-jump ───────────────────────────────────

@test "behind: detaches onto the newest tag and runs the refresh block" {
  _new_sandbox "1.0.0:1.1.0"
  _publish_release "g.txt" "release 1.2.0" "1.2.0"
  _run_update

  [ "$UPDATE_STATUS" -eq 0 ]
  _assert_detached_at_newest_tag
  _refresh_ran
  [[ "$UPDATE_OUTPUT" == *"1.2.0"* ]]
  # The post-jump refresh runs _devbot_detect_gpu (bin/update.sh). The sandbox
  # install has no .devbot.global.jsonc, so the helper hits its first guard —
  # asserting that message proves the GPU-detection call site is reached
  # (without depending on the host's GPU state).
  [[ "$UPDATE_OUTPUT" == *"gpu detection skipped"* ]]
}

@test "behind: runs the harnesses update loop" {
  _new_sandbox "1.0.0:1.1.0"
  _publish_release "g.txt" "release 1.2.0" "1.2.0"

  _run_update

  [ "$UPDATE_STATUS" -eq 0 ]
  _refresh_ran
  [ -f "${HARNESS_STUB_MARKER}" ]
}

@test "behind with dirty tree: stashes, jumps, reapplies cleanly" {
  _new_sandbox "1.0.0:1.1.0"
  _publish_release "g.txt" "release 1.2.0" "1.2.0"
  # Local unstaged edit to a file untouched by the new release.
  printf 'local tweak\n' >> "${INSTALL}/f.txt"

  _run_update

  [ "$UPDATE_STATUS" -eq 0 ]
  _assert_detached_at_newest_tag
  _refresh_ran
  # Stash popped cleanly: edit restored, no stash left behind.
  grep -q 'local tweak' "${INSTALL}/f.txt"
  run git -C "${INSTALL}" stash list
  [ "$status" -eq 0 ]
  [[ -z "$output" ]]
}

@test "behind with conflicting stash pop: warns and continues past it" {
  _new_sandbox "1.0.0:1.1.0"
  # New release touches f.txt (the same file the local edit touches) -> pop
  # will conflict. Feed a keypress on stdin for the ack.
  _publish_release "f.txt" "release 1.2.0" "1.2.0"
  printf 'local tweak\n' >> "${INSTALL}/f.txt"

  run bash -c "printf 'x\n' | bash '${INSTALL}/bin/update.sh'"
  UPDATE_STATUS="$status"
  UPDATE_OUTPUT="$output"

  [ "$UPDATE_STATUS" -eq 0 ]
  _refresh_ran
  # The conflict warning is shown (the ack wait itself is not observable on a
  # non-tty stdin, but the warn-and-continue contract is).
  [[ "$UPDATE_OUTPUT" == *"conflict"* ]]
  # Conflict left in the working tree for the user to fix later.
  run git -C "${INSTALL}" status --porcelain --untracked-files=no
  [[ "$output" == *"UU f.txt"* || "$output" == *"AA f.txt"* || "$output" == *"U"* ]]
}

# ── A release that stops tracking a file the machine modified ─────────────────

@test "behind: a release that untracks a modified file keeps it, cleanly" {
  _new_sandbox "1.0.0"
  _seed_untracked_pin_release "1.1.0" "1.2.0"

  _run_update

  [ "$UPDATE_STATUS" -eq 0 ]
  _assert_detached_at_newest_tag
  _refresh_ran
  # The machine's bumped pin survives — as an untracked, ignored local copy.
  grep -qx 'PIN=9.9.9' "${INSTALL}/src/agentic/pinmod/versions.env"
  # The transition leaves nothing behind: no conflict, no lingering stash, and a
  # tree that no longer reports the pin as modified.
  run git -C "${INSTALL}" diff --name-only --diff-filter=U
  [ -z "$output" ]
  run git -C "${INSTALL}" stash list
  [ -z "$output" ]
  # The fixture's machinery dirs are untracked by design; what matters is that
  # the pin no longer shows up as a modification.
  run git -C "${INSTALL}" status --porcelain -- src/agentic/pinmod
  [ -z "$output" ]
}

@test "behind: repairs an interrupted transition instead of aborting on the stash" {
  _new_sandbox "1.0.0"
  _seed_untracked_pin_release "1.1.0" "1.2.0"

  # Reproduce what an earlier release's update.sh leaves behind: stash, jump,
  # and a pop that hits modify/delete — an unmerged path plus a kept stash.
  git -C "${INSTALL}" stash push --include-untracked -m "update.sh auto-stash" >/dev/null
  _checkout_install_tag "1.2.0"
  run git -C "${INSTALL}" stash pop
  [ "$status" -ne 0 ]
  run git -C "${INSTALL}" diff --name-only --diff-filter=U
  [ -n "$output" ]

  _run_update

  # The repair runs before anything touches the index, so the update proceeds
  # instead of failing on "could not write index ... needs merge".
  [ "$UPDATE_STATUS" -eq 0 ]
  [[ "$UPDATE_OUTPUT" != *"could not write index"* ]]
  run git -C "${INSTALL}" diff --name-only --diff-filter=U
  [ -z "$output" ]
  run git -C "${INSTALL}" stash list
  [ -z "$output" ]
  grep -qx 'PIN=9.9.9' "${INSTALL}/src/agentic/pinmod/versions.env"
}

# ── Version recording (the per-project reinit trigger) ───────────────────────

@test "behind: records the release tag in the global config version" {
  _new_sandbox "1.0.0:1.1.0"
  printf '{\n  "gpu_enabled": false,\n  "version": ""\n}\n' > "${INSTALL}/.devbot.global.jsonc"
  _publish_release "g.txt" "release 1.2.0" "1.2.0"

  _run_update

  [ "$UPDATE_STATUS" -eq 0 ]
  assert_equal \
    "$(python3 "${INSTALL}/src/_shared/read_jsonc.py" "${INSTALL}/.devbot.global.jsonc" version)" \
    "1.2.0"
}

@test "behind: reconciles the global config against the dist schema" {
  _new_sandbox "1.0.0:1.1.0"
  # Dist schema gained a key and retired another; the runtime config drifts.
  cat > "${INSTALL}/.devbot.global.dist.jsonc" <<'JSONC_EOF'
{
  "version": "",
  "gpu_enabled": false,
  "new_key": "from-dist" // added upstream
}
JSONC_EOF
  cat > "${INSTALL}/.devbot.global.jsonc" <<'JSONC_EOF'
{
  "version": "",
  "gpu_enabled": true,
  "retired_key": true
}
JSONC_EOF
  _publish_release "g.txt" "release 1.2.0" "1.2.0"

  # Assert reconciliation, not host GPU detection: the post-jump refresh
  # rewrites gpu_enabled from the machine, which differs on CI.
  export DEVBOT_SKIP_GPU_DETECT=1
  _run_update

  [ "$UPDATE_STATUS" -eq 0 ]
  # The added key lands with its dist value; the retired key is gone; the
  # runtime value of a shared key is preserved (gpu_enabled stays true).
  assert_equal \
    "$(python3 "${INSTALL}/src/_shared/read_jsonc.py" "${INSTALL}/.devbot.global.jsonc" new_key)" \
    "from-dist"
  run python3 -c "
import sys
sys.path.insert(0, '${INSTALL}/src/_shared')
from read_jsonc import load_jsonc
d = load_jsonc('${INSTALL}/.devbot.global.jsonc')
assert 'retired_key' not in d, d
assert d['gpu_enabled'] is True, d
print('RECONCILED')
"
  assert_success
  assert_output "RECONCILED"
  [[ "$UPDATE_OUTPUT" == *"Global config reconciliation"* ]]
}

@test "behind: a broken dist config does not abort the update" {
  _new_sandbox "1.0.0:1.1.0"
  # Runtime config is valid; the dist template is unparseable, so the
  # reconciler errors. Update must warn and continue (never abort on it).
  printf '{\n  "version": \n' > "${INSTALL}/.devbot.global.dist.jsonc"
  printf '{\n  "gpu_enabled": false,\n  "version": ""\n}\n' > "${INSTALL}/.devbot.global.jsonc"
  _publish_release "g.txt" "release 1.2.0" "1.2.0"

  _run_update

  [ "$UPDATE_STATUS" -eq 0 ]
  [[ "$UPDATE_OUTPUT" == *"Global config reconciliation"* ]]
  [[ "$UPDATE_OUTPUT" == *"left as-is"* ]]
  # The release is still recorded — the reconcile failure did not abort it.
  assert_equal \
    "$(python3 "${INSTALL}/src/_shared/read_jsonc.py" "${INSTALL}/.devbot.global.jsonc" version)" \
    "1.2.0"
}

@test "a real update hands the reinit to one init --all call" {
  _new_sandbox "1.0.0:1.1.0"
  local p1="${SANDBOX}/p1" p2="${SANDBOX}/p2"
  mkdir -p "${p1}" "${p2}"
  cat > "${INSTALL}/.devbot.global.jsonc" <<JSONC_EOF
{
  "gpu_enabled": false,
  "version": "",
  "projects": ["${p1}", "${p2}"]
}
JSONC_EOF
  # The reinit stub records how it was invoked: the fan-out over the registered
  # projects belongs to `init --all`, so update hands it over in one call.
  cat > "${INSTALL}/bin/init.sh" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "${SANDBOX}/reinited"
EOF
  _publish_release "g.txt" "release 1.2.0" "1.2.0"

  _run_update

  [ "$UPDATE_STATUS" -eq 0 ]
  [ "$(wc -l < "${SANDBOX}/reinited")" -eq 1 ]
  run grep -F -- "--all" "${SANDBOX}/reinited"
  assert_success
}

# ── Auto mode, behind ────────────────────────────────────────────────────────

@test "--auto behind: updates and records the version" {
  _new_sandbox "1.0.0:1.1.0"
  printf '{\n  "gpu_enabled": false,\n  "version": ""\n}\n' > "${INSTALL}/.devbot.global.jsonc"
  _publish_release "g.txt" "release 1.2.0" "1.2.0"

  _run_update --auto

  [ "$UPDATE_STATUS" -eq 0 ]
  _assert_detached_at_newest_tag
  assert_equal \
    "$(python3 "${INSTALL}/src/_shared/read_jsonc.py" "${INSTALL}/.devbot.global.jsonc" version)" \
    "1.2.0"
}

# ── Shallow installs (install.sh clones with --depth 1) ──────────────────────

@test "shallow install: a behind branch still updates" {
  # INSTALL is a depth-1 clone detached at 1.0.0; fetching tags must still
  # connect 1.1.0 to HEAD and classify it behind.
  _new_shallow_sandbox 1.0.0
  _run_update --auto

  [ "$UPDATE_STATUS" -eq 0 ]
  assert_equal "$(git -C "${INSTALL}" rev-parse HEAD)" "$(git -C "${INSTALL}" rev-parse '1.1.0^{commit}')"
  _refresh_ran
}
