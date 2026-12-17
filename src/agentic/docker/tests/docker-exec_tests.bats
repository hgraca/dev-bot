#!/usr/bin/env bats
# =============================================================================
# src/agentic/docker/tests/docker-exec_tests.bats
# Guards target resolution: a named service wins, the only running container is
# picked, ambiguity refuses instead of guessing. docker is stubbed, so nothing
# reaches a daemon.
# =============================================================================

setup() {
    bats_load_library bats-support
    bats_load_library bats-assert

    TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
    MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
    TOOL="$MODULE_DIR/tools/docker-exec.mcp.sh"

    STUBS="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$STUBS"
    RECORD="$BATS_TEST_TMPDIR/docker-args"
    cat >"$STUBS/docker" <<STUB
#!/usr/bin/env bash
printf '%s\\n' "\$@" >>"$RECORD"
printf 'PWD=%s\\n' "\$PWD" >>"$RECORD"
case "\$*" in
  "compose "*) printf '%s\\n' "\${DOCKER_PS_ROWS:-}" ;;
  "exec "*) exit 0 ;;
  *) exit 0 ;;
esac
STUB
    chmod +x "$STUBS/docker"
    export PATH="$STUBS:$PATH"
}

@test "mcp-meta describes the tool" {
    run bash "$TOOL" mcp-meta
    assert_success
    assert_output --partial '"name":"docker-exec"'
    assert_output --partial 'without naming it'
}

@test "--path takes a registered project name" {
    local proj="$BATS_TEST_TMPDIR/projects/sibling"
    mkdir -p "$proj"
    # Physical spelling: the child bash resets $PWD to getcwd(), which on macOS
    # differs from the /var/folders symlink the resolver keeps.
    proj="$(cd "$proj" && pwd -P)"
    local cfg="$BATS_TEST_TMPDIR/global.jsonc"
    printf '{"projects": ["%s"]}\n' "$proj" >"$cfg"
    export DOCKER_PS_ROWS='{"Name":"app-1","Service":"app","State":"running"}'

    run env DEV_BOT_GLOBAL_CONFIG="$cfg" bash "$TOOL" --path sibling php -v

    assert_success
    run cat "$RECORD"
    assert_output --partial "PWD=${proj}"
}

@test "a single running container is picked without --service" {
    export DOCKER_PS_ROWS='{"Name":"transfers-app-1","Service":"app","State":"running"}'
    run bash "$TOOL" php -v
    assert_success
    run cat "$RECORD"
    assert_output --partial "exec"
    assert_output --partial "transfers-app-1"
    assert_output --partial "php"
}

@test "--service selects among several containers" {
    export DOCKER_PS_ROWS='{"Name":"proj-app-1","Service":"app","State":"running"}
{"Name":"proj-db-1","Service":"db","State":"running"}'
    run bash "$TOOL" --service db mysql -e "select 1"
    assert_success
    run cat "$RECORD"
    assert_output --partial "proj-db-1"
    refute_output --partial "proj-app-1"
}

@test "several candidates without --service refuse instead of guessing" {
    export DOCKER_PS_ROWS='{"Name":"proj-app-1","Service":"app","State":"running"}
{"Name":"proj-db-1","Service":"db","State":"running"}'
    run bash "$TOOL" php -v
    assert_equal "$status" 3
    assert_output --partial "several containers match"
    assert_output --partial "proj-db-1"
}

@test "an unknown service lists the available ones" {
    export DOCKER_PS_ROWS='{"Name":"proj-app-1","Service":"app","State":"running"}'
    run bash "$TOOL" --service nope php -v
    assert_equal "$status" 3
    assert_output --partial "services: app"
}

@test "--list prints the containers and runs nothing" {
    export DOCKER_PS_ROWS='{"Name":"proj-app-1","Service":"app","State":"running"}'
    run bash "$TOOL" --list
    assert_success
    assert_output --partial "proj-app-1"
    refute_output --partial "exec"
}

@test "no command is a usage error" {
    export DOCKER_PS_ROWS='{"Name":"proj-app-1","Service":"app","State":"running"}'
    run bash "$TOOL"
    assert_equal "$status" 2
    assert_output --partial "no command given"
}

@test "a stopped container is never selected" {
    export DOCKER_PS_ROWS='{"Name":"proj-app-1","Service":"app","State":"exited"}'
    run bash "$TOOL" php -v
    assert_equal "$status" 3
    assert_output --partial "no running container"
}

@test "compose file under .docker/ is found and passed with -f" {
    local proj="$BATS_TEST_TMPDIR/proj"
    mkdir -p "$proj/.docker"
    : > "$proj/.docker/compose.dev.yml"
    proj="$(cd "$proj" && pwd -P)"
    export DOCKER_PS_ROWS='{"Name":"proj-app-1","Service":"app","State":"running"}'

    run bash "$TOOL" --path "$proj" --list

    assert_success
    assert_output --partial "proj-app-1"
    run cat "$RECORD"
    assert_output --partial "compose"
    grep -Fxq -- "-f" "$RECORD"
    assert_output --partial ".docker/compose.dev.yml"
    assert_output --partial "--project-directory"
    # Compose takes the project dir from the -f file; pinned back to the root
    assert_output --partial "$proj"
}

@test "a root compose file needs no -f override" {
    local proj="$BATS_TEST_TMPDIR/proj"
    mkdir -p "$proj"
    : > "$proj/compose.yml"
    proj="$(cd "$proj" && pwd -P)"
    export DOCKER_PS_ROWS='{"Name":"proj-app-1","Service":"app","State":"running"}'

    run bash "$TOOL" --path "$proj" --list

    assert_success
    run cat "$RECORD"
    run grep -Fxq -- "-f" "$RECORD"
    assert_failure
    run grep -Fxq -- "--project-directory" "$RECORD"
    assert_failure
}

@test "a root .env COMPOSE_FILE is honoured instead of an injected -f" {
    local proj="$BATS_TEST_TMPDIR/proj"
    mkdir -p "$proj/.docker"
    : > "$proj/.docker/compose.dev.yml"
    printf 'COMPOSE_FILE=.docker/compose.dev.yml\n' > "$proj/.env"
    proj="$(cd "$proj" && pwd -P)"
    export DOCKER_PS_ROWS='{"Name":"proj-app-1","Service":"app","State":"running"}'

    run bash "$TOOL" --path "$proj" --list

    assert_success
    run grep -Fxq -- "-f" "$RECORD"
    assert_failure
}

@test "compose files in .docker/ and docker/ refuse instead of guessing" {
    local proj="$BATS_TEST_TMPDIR/proj"
    mkdir -p "$proj/.docker" "$proj/docker"
    : > "$proj/.docker/compose.yml"
    : > "$proj/docker/compose.yml"
    proj="$(cd "$proj" && pwd -P)"

    run bash "$TOOL" --path "$proj" --list

    assert_equal "$status" 1
    assert_output --partial "several directories"
}

@test "a lone compose.override.yml is named as having no base file" {
    local proj="$BATS_TEST_TMPDIR/proj"
    mkdir -p "$proj/.docker"
    : > "$proj/.docker/compose.override.yml"
    proj="$(cd "$proj" && pwd -P)"

    run bash "$TOOL" --path "$proj" --list

    assert_equal "$status" 1
    assert_output --partial "no single base compose file"
}

@test "several compose files under .docker/ refuse instead of guessing" {
    local proj="$BATS_TEST_TMPDIR/proj"
    mkdir -p "$proj/.docker"
    : > "$proj/.docker/compose.yml"
    : > "$proj/.docker/compose.dev.yml"
    proj="$(cd "$proj" && pwd -P)"

    run bash "$TOOL" --path "$proj" --list

    assert_equal "$status" 1
    assert_output --partial "no single base compose file"
}
