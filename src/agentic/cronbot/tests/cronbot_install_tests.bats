#!/usr/bin/env bats
# =============================================================================
# src/agentic/cronbot/tests/cronbot_install_tests.bats
# Cron registration for the tick: idempotent, user-level, nothing duplicated.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  MODULE_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." && pwd)"
  SANDBOX="$(mktemp -d)"

  export DEV_BOT_ROOT="${SANDBOX}/dev-bot"
  export HOME="${SANDBOX}/home"
  export XDG_STATE_HOME="${SANDBOX}/state"
  export XDG_CONFIG_HOME="${SANDBOX}/config"
  export CRONTAB_STORE="${SANDBOX}/crontab.store"
  export DEV_BOT_AUTOBOT_ALLOW_ROOT=1
  unset DEV_BOT_AUTOBOT

  mkdir -p "${DEV_BOT_ROOT}/bin" "${HOME}"
  printf '#!/usr/bin/env bash\nexit 0\n' >"${DEV_BOT_ROOT}/bin/devbot"
  chmod +x "${DEV_BOT_ROOT}/bin/devbot"

  cat >"${SANDBOX}/crontab" <<'SH'
#!/usr/bin/env bash
case "${1:-}" in
  -l)
    if [[ -f "${CRONTAB_STORE}" ]]; then cat "${CRONTAB_STORE}"; else exit 1; fi
    ;;
  *)
    cp "${1}" "${CRONTAB_STORE}"
    ;;
esac
SH
  chmod +x "${SANDBOX}/crontab"
  export DEV_BOT_CRONTAB="${SANDBOX}/crontab"
}

teardown() {
  rm -rf "${SANDBOX}"
}

@test "registers one cron entry pointing at the devbot tool" {
  run bash "${MODULE_DIR}/install.sh"
  assert_success
  run cat "${CRONTAB_STORE}"
  assert_output --partial "# >>> devbot:cronbot >>>"
  assert_output --partial "${DEV_BOT_ROOT}/bin/devbot"
  assert_output --partial "tool cronbot tick"
  assert_output --partial "${XDG_STATE_HOME}/devbot/cronbot.log"
  assert_output --partial "autobot.env"
  assert_output --partial "XDG_STATE_HOME='${XDG_STATE_HOME}'"
  assert_output --partial "XDG_CONFIG_HOME='${XDG_CONFIG_HOME}'"
}

@test "is idempotent across runs" {
  bash "${MODULE_DIR}/install.sh" >/dev/null
  bash "${MODULE_DIR}/install.sh" >/dev/null
  run grep -c '^# >>> devbot:cronbot >>>$' "${CRONTAB_STORE}"
  assert_output "1"
  run grep -c '^# <<< devbot:cronbot <<<$' "${CRONTAB_STORE}"
  assert_output "1"
}

@test "keeps unrelated entries" {
  printf '0 3 * * * /usr/bin/something\n' >"${CRONTAB_STORE}"
  run bash "${MODULE_DIR}/install.sh"
  assert_success
  run cat "${CRONTAB_STORE}"
  assert_output --partial "/usr/bin/something"
  assert_output --partial "tool cronbot tick"
}

@test "replaces a stale block rather than appending to it" {
  cat >"${CRONTAB_STORE}" <<EOF
# >>> devbot:cronbot >>>
* * * * * /old/path/devbot tool cronbot tick
# <<< devbot:cronbot <<<
EOF
  run bash "${MODULE_DIR}/install.sh"
  assert_success
  run grep -c '/old/path/devbot' "${CRONTAB_STORE}"
  assert_output "0"
  run grep -c 'tool cronbot tick' "${CRONTAB_STORE}"
  assert_output "1"
}

@test "refuses a credentials file that is not mode 600" {
  mkdir -p "${XDG_CONFIG_HOME}/devbot"
  printf 'export JIRA_API_TOKEN=x\n' >"${XDG_CONFIG_HOME}/devbot/autobot.env"
  chmod 644 "${XDG_CONFIG_HOME}/devbot/autobot.env"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "chmod 600"
  assert [ ! -f "${CRONTAB_STORE}" ]
}

@test "refuses a path that cannot be written safely into a crontab" {
  DEV_BOT_ROOT="${SANDBOX}/dev bot"
  mkdir -p "${DEV_BOT_ROOT}/bin"
  cp "${DEV_BOT_ROOT}/../dev-bot/bin/devbot" "${DEV_BOT_ROOT}/bin/devbot" 2>/dev/null || true
  printf '#!/usr/bin/env bash\nexit 0\n' >"${DEV_BOT_ROOT}/bin/devbot"
  chmod +x "${DEV_BOT_ROOT}/bin/devbot"
  export DEV_BOT_ROOT

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "unsafe path"
  assert_output --partial "dev bot"
  assert [ ! -f "${CRONTAB_STORE}" ]
}

@test "does nothing when switched off" {
  export DEV_BOT_AUTOBOT=off
  run bash "${MODULE_DIR}/install.sh"
  assert_success
  assert [ ! -f "${CRONTAB_STORE}" ]
}

@test "refuses a PATH entry containing a space" {
  # The installer derives the cron PATH from where each tool lives, so the tool has to be there.
  mkdir -p "${SANDBOX}/with space"
  printf '#!/usr/bin/env bash\nexit 0\n' >"${SANDBOX}/with space/bun"
  chmod +x "${SANDBOX}/with space/bun"
  PATH="${SANDBOX}/with space:${PATH}"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "unsafe path"
  assert_output --partial "with space"
  assert [ ! -f "${CRONTAB_STORE}" ]
}

@test "drops a leftover autobot cron block" {
  cat >"${CRONTAB_STORE}" <<'CRON'
# >>> devbot:autobot >>>
* * * * * old entry
# <<< devbot:autobot <<<
0 1 * * * unrelated job
CRON

  run bash "${MODULE_DIR}/install.sh"
  assert_success
  run cat "${CRONTAB_STORE}"
  refute_output --partial "devbot:autobot"
  assert_output --partial "unrelated job"
}

@test "drops a leftover slackbot cron block" {
  cat >"${CRONTAB_STORE}" <<'CRON'
# >>> devbot:slackbot >>>
* * * * * old entry
# <<< devbot:slackbot <<<
0 1 * * * unrelated job
CRON

  run bash "${MODULE_DIR}/install.sh"
  assert_success
  run cat "${CRONTAB_STORE}"
  refute_output --partial "devbot:slackbot"
  assert_output --partial "unrelated job"
}

@test "moves a leftover slackbot state dir to cronbot" {
  mkdir -p "${XDG_STATE_HOME}/devbot/slackbot/parks/task-1"
  printf '{"question":"why?"}\n' >"${XDG_STATE_HOME}/devbot/slackbot/parks/task-1/park.json"

  run bash "${MODULE_DIR}/install.sh"
  assert_success
  run cat "${XDG_STATE_HOME}/devbot/cronbot/parks/task-1/park.json"
  assert_output --partial '"question":"why?"'
  assert [ ! -d "${XDG_STATE_HOME}/devbot/slackbot" ]
}

@test "merges park files from a leftover slackbot state dir" {
  mkdir -p "${XDG_STATE_HOME}/devbot/cronbot/parks/conn-a"
  printf 'new\n' >"${XDG_STATE_HOME}/devbot/cronbot/parks/conn-a/thread-1.json"
  mkdir -p "${XDG_STATE_HOME}/devbot/slackbot/parks/conn-a" \
    "${XDG_STATE_HOME}/devbot/slackbot/parks/conn-b" \
    "${XDG_STATE_HOME}/devbot/slackbot/parks/conn-empty"
  printf 'old\n' >"${XDG_STATE_HOME}/devbot/slackbot/parks/conn-a/thread-1.json"
  printf 'pending\n' >"${XDG_STATE_HOME}/devbot/slackbot/parks/conn-a/thread-2.json"
  printf 'other\n' >"${XDG_STATE_HOME}/devbot/slackbot/parks/conn-b/thread-3.json"

  run bash "${MODULE_DIR}/install.sh"
  assert_success
  assert_output --partial "merged 2 park file(s)"
  assert_output --partial "state file conn-a/thread-1.json exists in ${XDG_STATE_HOME}/devbot/cronbot — left in"

  run cat "${XDG_STATE_HOME}/devbot/cronbot/parks/conn-a/thread-2.json"
  assert_output --partial "pending"
  run cat "${XDG_STATE_HOME}/devbot/cronbot/parks/conn-b/thread-3.json"
  assert_output --partial "other"
  # The newer file wins; the colliding legacy park stays where it is.
  run cat "${XDG_STATE_HOME}/devbot/cronbot/parks/conn-a/thread-1.json"
  assert_output --partial "new"
  assert [ -f "${XDG_STATE_HOME}/devbot/slackbot/parks/conn-a/thread-1.json" ]
  # An empty legacy connection dir is not an error; it is simply swept up.
  assert [ ! -d "${XDG_STATE_HOME}/devbot/slackbot/parks/conn-empty" ]
}

@test "moves root conversation state files when merging state dirs" {
  mkdir -p "${XDG_STATE_HOME}/devbot/cronbot/parks" \
    "${XDG_STATE_HOME}/devbot/slackbot/parks"
  printf 'new\n' >"${XDG_STATE_HOME}/devbot/cronbot/conn-a.json"
  printf 'old\n' >"${XDG_STATE_HOME}/devbot/slackbot/conn-a.json"
  printf 'watermark\n' >"${XDG_STATE_HOME}/devbot/slackbot/conn-b.json"

  run bash "${MODULE_DIR}/install.sh"
  assert_success
  assert_output --partial "merged 1 park file(s)"
  assert_output --partial "state file conn-a.json exists in ${XDG_STATE_HOME}/devbot/cronbot"

  run cat "${XDG_STATE_HOME}/devbot/cronbot/conn-b.json"
  assert_output --partial "watermark"
  # The newer state file is not overwritten by the legacy one.
  run cat "${XDG_STATE_HOME}/devbot/cronbot/conn-a.json"
  assert_output --partial "new"
}

@test "keeps a balanced jirabot cron block" {
  cat >"${CRONTAB_STORE}" <<'CRON'
# >>> devbot:jirabot >>>
* * * * * /old/path/devbot tool jirabot tick
# <<< devbot:jirabot <<<
CRON

  run bash "${MODULE_DIR}/install.sh"
  assert_success
  run cat "${CRONTAB_STORE}"
  assert_output --partial "devbot:jirabot"
  assert_output --partial "tool jirabot tick"
  assert_output --partial "tool cronbot tick"
}

@test "refuses an unpaired jirabot block and leaves the crontab alone" {
  cat >"${CRONTAB_STORE}" <<'CRON'
# >>> devbot:jirabot >>>
0 1 * * * unrelated job
CRON
  before="$(cat "${CRONTAB_STORE}")"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "unpaired devbot markers"
  run cat "${CRONTAB_STORE}"
  assert_output "${before}"
}

@test "refuses mismatched marker arrows and leaves the crontab alone" {
  cat >"${CRONTAB_STORE}" <<'CRON'
# >>> devbot:slackbot <<<
0 1 * * * unrelated job
CRON
  before="$(cat "${CRONTAB_STORE}")"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "unpaired devbot markers"
  run cat "${CRONTAB_STORE}"
  assert_output "${before}"
}

@test "drops the cronbot and slackbot blocks when switched off" {
  export DEV_BOT_AUTOBOT=off
  cat >"${CRONTAB_STORE}" <<'CRON'
# >>> devbot:slackbot >>>
* * * * * old entry
# <<< devbot:slackbot <<<
# >>> devbot:cronbot >>>
* * * * * /devbot tool cronbot tick
# <<< devbot:cronbot <<<
0 1 * * * unrelated job
CRON

  run bash "${MODULE_DIR}/install.sh"
  assert_success
  run cat "${CRONTAB_STORE}"
  refute_output --partial "devbot:slackbot"
  refute_output --partial "devbot:cronbot"
  assert_output --partial "unrelated job"
}

@test "removes a stale legacy tick lock" {
  mkdir -p "${XDG_STATE_HOME}/devbot/cronbot/parks" \
    "${XDG_STATE_HOME}/devbot/slackbot/tick.lock"
  sleep 0 &
  dead=$!
  wait "${dead}" || true
  printf '{"pid":%d}\n' "${dead}" >"${XDG_STATE_HOME}/devbot/slackbot/tick.lock/owner"

  run bash "${MODULE_DIR}/install.sh"
  assert_success
  assert [ ! -d "${XDG_STATE_HOME}/devbot/slackbot/tick.lock" ]
}

@test "refuses to move state while a slackbot tick holds its lock" {
  mkdir -p "${XDG_STATE_HOME}/devbot/slackbot/tick.lock"
  printf '{"pid":%d}\n' "$$" >"${XDG_STATE_HOME}/devbot/slackbot/tick.lock/owner"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "a slackbot tick is running"
  assert [ ! -f "${CRONTAB_STORE}" ]
  assert [ -d "${XDG_STATE_HOME}/devbot/slackbot/tick.lock" ]
}

@test "fails and registers nothing when the state dir cannot be moved" {
  mkdir -p "${XDG_STATE_HOME}/devbot/slackbot/parks"
  chmod 555 "${XDG_STATE_HOME}/devbot"

  run bash "${MODULE_DIR}/install.sh"
  chmod 755 "${XDG_STATE_HOME}/devbot"
  assert_failure
  assert_output --partial "could not move"
  assert [ ! -f "${CRONTAB_STORE}" ]
  assert [ -d "${XDG_STATE_HOME}/devbot/slackbot" ]
}

@test "refuses to merge while a cronbot tick holds its lock" {
  mkdir -p "${XDG_STATE_HOME}/devbot/cronbot/tick.lock" \
    "${XDG_STATE_HOME}/devbot/slackbot/parks"
  printf '{"pid":%d}\n' "$$" >"${XDG_STATE_HOME}/devbot/cronbot/tick.lock/owner"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "a cronbot tick is running"
  assert [ ! -f "${CRONTAB_STORE}" ]
  assert [ -d "${XDG_STATE_HOME}/devbot/slackbot/parks" ]
}

@test "fails when the crontab cannot be read" {
  export DEV_BOT_AUTOBOT=off
  cat >"${SANDBOX}/crontab" <<'SH'
#!/usr/bin/env bash
echo "crontab: permission denied" >&2
exit 1
SH
  chmod +x "${SANDBOX}/crontab"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "could not read the crontab"
}

@test "restores the previous crontab and state when the new entry fails" {
  mkdir -p "${XDG_STATE_HOME}/devbot/slackbot/parks"
  cat >"${CRONTAB_STORE}" <<'CRON'
# >>> devbot:slackbot >>>
* * * * * old entry
# <<< devbot:slackbot <<<
0 1 * * * unrelated job
CRON
  before="$(cat "${CRONTAB_STORE}")"
  writes="${SANDBOX}/writes"
  printf '0\n' >"${writes}"
  cat >"${SANDBOX}/crontab" <<SH
#!/usr/bin/env bash
case "\${1:-}" in
  -l) cat "${CRONTAB_STORE}" ;;
  *)
    n=\$(cat "${writes}"); n=\$((n + 1)); echo "\${n}" >"${writes}"
    [ "\${n}" -eq 2 ] && exit 1
    cp "\${1}" "${CRONTAB_STORE}"
    ;;
esac
SH
  chmod +x "${SANDBOX}/crontab"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "could not install the crontab"
  run cat "${CRONTAB_STORE}"
  assert_output "${before}"
  # The state move is rolled back with the schedule.
  assert [ -d "${XDG_STATE_HOME}/devbot/slackbot/parks" ]
  assert [ ! -d "${XDG_STATE_HOME}/devbot/cronbot" ]
}

@test "moves a leftover slackbot state dir when switched off" {
  export DEV_BOT_AUTOBOT=off
  mkdir -p "${XDG_STATE_HOME}/devbot/slackbot/parks/task-1"

  run bash "${MODULE_DIR}/install.sh"
  assert_success
  assert [ -d "${XDG_STATE_HOME}/devbot/cronbot/parks/task-1" ]
  assert [ ! -d "${XDG_STATE_HOME}/devbot/slackbot" ]
}

@test "refuses to rewrite a crontab with an unclosed marker and leaves it alone" {
  cat >"${CRONTAB_STORE}" <<'CRON'
# >>> devbot:slackbot >>>
0 1 * * * unrelated job
CRON
  before="$(cat "${CRONTAB_STORE}")"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "unpaired devbot markers"
  run cat "${CRONTAB_STORE}"
  assert_output "${before}"
  assert_output --partial "unrelated job"
}

@test "refuses a crontab with a duplicate start marker and leaves it alone" {
  cat >"${CRONTAB_STORE}" <<'CRON'
# >>> devbot:cronbot >>>
# >>> devbot:cronbot >>>
0 1 * * * unrelated job
# <<< devbot:cronbot <<<
CRON
  before="$(cat "${CRONTAB_STORE}")"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "unpaired devbot markers"
  run cat "${CRONTAB_STORE}"
  assert_output "${before}"
}

@test "refuses a crontab with an orphan end marker and leaves it alone" {
  cat >"${CRONTAB_STORE}" <<'CRON'
# <<< devbot:slackbot <<<
0 1 * * * unrelated job
CRON
  before="$(cat "${CRONTAB_STORE}")"

  run bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial "unpaired devbot markers"
  run cat "${CRONTAB_STORE}"
  assert_output "${before}"
}
