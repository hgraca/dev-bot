#!/usr/bin/env bash
# src/agentic/sonarqube/functions.sh
# Shared helpers for the SonarQube module scripts (install/update/pre/launcher/down).

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../_shared/functions.sh
source "${MODULE_DIR}/../../_shared/functions.sh"

# The official SonarQube MCP server image. versions.env pins the tag; a machine
# can override the whole image (e.g. a tag aligned to its SonarQube Server
# version) with SONARQUBE_MCP_IMAGE.
_sonarqube_image() {
  local tag=""
  _devbot_versions_env_source "${MODULE_DIR}"
  tag="${SONARQUBE_MCP_IMAGE_TAG:-latest}"
  printf '%s' "${SONARQUBE_MCP_IMAGE:-sonarsource/sonarqube-mcp:${tag}}"
}

# ── Shared gateway layout ────────────────────────────────────────────────────
# One HTTP gateway container per project, rendered under storage/sonarqube/.
_sonarqube_runtime_root() {
  printf '%s/storage/sonarqube' "${DEV_BOT_ROOT}"
}

_sonarqube_project_root() {
  (cd "$1" && pwd)
}

# The declared project_name, falling back to the directory basename.
_sonarqube_project_name() {
  local project_dir="$1" name=""
  local reader="${MODULE_DIR}/../../_shared/read_jsonc.py"
  if [[ -f "${project_dir}/.devbot.project.jsonc" && -f "${reader}" ]]; then
    name="$(python3 "${reader}" "${project_dir}/.devbot.project.jsonc" project_name 2>/dev/null || true)"
  fi
  if [[ -z "${name}" || "${name}" == "null" ]]; then
    name="$(basename "${project_dir}")"
  fi
  printf '%s' "${name}"
}

_sonarqube_hash16() {
  printf '%s' "$1" |
    python3 -c 'import hashlib, sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest()[:16])'
}

# Container and runtime slug: project name, project path hash, and token
# digest. The token digest isolates the startup token's capability state, so
# only sessions sharing a credential share one gateway.
_sonarqube_slug() {
  local project_dir folded hash token_hash
  project_dir="$(_sonarqube_project_root "$1")"
  folded="$(printf '%s' "$(_sonarqube_project_name "${project_dir}")" | tr -c 'A-Za-z0-9._-' '-')"
  hash="$(_sonarqube_hash16 "${project_dir}")"
  token_hash="$(_sonarqube_hash16 "${SONARQUBE_TOKEN:-}")"
  printf '%s-%s-%s' "${folded}" "${hash}" "${token_hash}"
}

# The module lifecycle lock, on fd 203 for the caller to release. 203 is never
# fd 200 (_devbot_lock_wait's registry descriptor) or 201 (the up lock).
_sonarqube_lock() {
  mkdir -p "$(_sonarqube_runtime_root)" 2>/dev/null || return 1
  { exec 203>"$(_sonarqube_runtime_root)/.lock"; } 2>/dev/null || return 1
  _devbot_lock_acquire 203 "${SONARQUBE_LOCK_WAIT:-30}" \
    "sonarqube — another gateway start is in progress" >&2
}

_sonarqube_unlock() {
  { exec 203>&-; } 2>/dev/null || true
}

# Per-project compose lock: serialises a slow image pull for one project without
# blocking every other project's gateway start.
_sonarqube_compose_lock() {
  local slug="$1" dir
  dir="$(_sonarqube_runtime_root)/${slug}"
  mkdir -p "${dir}" 2>/dev/null || return 1
  { exec 203>"${dir}/up.lock"; } 2>/dev/null || return 1
  _devbot_lock_acquire 203 "${SONARQUBE_UP_LOCK_WAIT:-300}" \
    "sonarqube — another session is starting this project's gateway" >&2
}

# A persisted allocation is stale once the project it recorded no longer exists
# on disk; its port can be reused. An allocation with no `project` marker is
# treated as live (conservative).
_sonarqube_allocation_active() {
  local dir="$1" project=""
  if [[ -f "${dir}/project" ]]; then
    project="$(cat "${dir}/project" 2>/dev/null || true)"
    [[ -n "${project}" && -d "${project}" ]]
    return
  fi
  return 0
}

_sonarqube_port_available() {
  python3 - "$1" <<'PY'
import socket, sys

sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
try:
    sock.bind(("127.0.0.1", int(sys.argv[1])))
except OSError:
    sys.exit(1)
finally:
    sock.close()
PY
}

# The project's persisted loopback port: allocated on first use, stable after.
_sonarqube_port() {
  local project_dir="$1" slug="$2" root dir file port base candidate used f other
  root="$(_sonarqube_runtime_root)"
  dir="${root}/${slug}"
  file="${dir}/port"
  mkdir -p "${dir}" || return 1
  printf '%s' "${project_dir}" > "${dir}/project"
  if [[ -f "${file}" ]]; then
    port="$(cat "${file}" 2>/dev/null || true)"
    if [[ "${port}" =~ ^[0-9]+$ ]] && (( port >= 1024 && port <= 65535 )); then
      local running
      running="$(docker inspect -f '{{.State.Running}}' "dev-bot-sonarqube-mcp-${slug}" 2>/dev/null || true)"
      if [[ "${running}" == "true" ]] || _sonarqube_port_available "${port}"; then
        printf '%s' "${port}"
        return 0
      fi
    fi
  fi
  base="${SONARQUBE_PORT_BASE:-18600}"
  used=" "
  for f in "${root}"/*/port; do
    [[ -f "${f}" ]] || continue
    other="$(dirname "${f}")"
    [[ "${other}" == "${dir}" ]] && continue
    _sonarqube_allocation_active "${other}" || continue
    used+="$(cat "${f}" 2>/dev/null) "
  done
  candidate="${base}"
  while (( candidate < base + 100 )); do
    if [[ "${used}" != *" ${candidate} "* ]] && _sonarqube_port_available "${candidate}"; then
      printf '%s' "${candidate}" > "${file}.tmp" && mv "${file}.tmp" "${file}"
      printf '%s' "${candidate}"
      return 0
    fi
    candidate=$((candidate + 1))
  done
  return 1
}

# URL and project key define the one shared gateway's target: a session that
# asks for different values is refused instead of recreating the gateway under
# another session's feet. Per-session settings travel as request headers.
_sonarqube_check_config() {
  local slug="$1" dir url_file key_file url key
  dir="$(_sonarqube_runtime_root)/${slug}"
  mkdir -p "${dir}" || return 1
  url_file="${dir}/url"
  key_file="${dir}/project_key"
  url="${SONARQUBE_URL:-}"
  key="${SONARQUBE_PROJECT_KEY:-}"
  if [[ -f "${url_file}" && "$(cat "${url_file}")" != "${url}" ]]; then
    echo "FATAL: this project's SonarQube gateway uses a different SONARQUBE_URL — run 'devbot down' before switching." >&2
    return 1
  fi
  if [[ -f "${key_file}" && "$(cat "${key_file}")" != "${key}" ]]; then
    echo "FATAL: this project's SonarQube gateway uses a different SONARQUBE_PROJECT_KEY — run 'devbot down' before switching." >&2
    return 1
  fi
  [[ -f "${url_file}" ]] || printf '%s' "${url}" > "${url_file}"
  [[ -f "${key_file}" ]] || printf '%s' "${key}" > "${key_file}"
}

# The token override writes only the ${SONARQUBE_TOKEN} reference — never a
# value — so compose interpolates it at create time without the shared base
# definition changing when a session's token does.
_sonarqube_write_token_override() {
  local slug="$1" dir="$2"
  local file="${dir}/docker-compose.token.yml"
  cat > "${file}" <<EOF
services:
  sonarqube-mcp-${slug}:
    environment:
      SONARQUBE_TOKEN: "\${SONARQUBE_TOKEN}"
EOF
}

# Writes the rendered compose (and its token override) and sets
# _SONARQUBE_COMPOSE_FILE, _SONARQUBE_TOKEN_OVERRIDE and
# _SONARQUBE_COMPOSE_CHANGED (1 when the base definition changed).
_sonarqube_write_compose() {
  local project_dir="$1" slug="$2" port="$3"
  local dir file token_file tmp image
  dir="$(_sonarqube_runtime_root)/${slug}"
  file="${dir}/docker-compose.yml"
  token_file="${dir}/docker-compose.token.yml"
  mkdir -p "${dir}" || return 1
  image="$(_sonarqube_image)"
  tmp="$(mktemp "${dir}/.compose.XXXXXX")"
  if ! python3 "${MODULE_DIR}/render_compose.py" \
    --project-dir "${project_dir}" \
    --slug "${slug}" \
    --port "${port}" \
    --image "${image}" \
    --global-config "$(_devbot_global_config)" > "${tmp}"; then
    rm -f "${tmp}"
    return 1
  fi
  _SONARQUBE_COMPOSE_CHANGED=0
  if [[ ! -f "${file}" ]] || ! cmp -s "${tmp}" "${file}"; then
    _SONARQUBE_COMPOSE_CHANGED=1
    mv "${tmp}" "${file}"
  else
    rm -f "${tmp}"
  fi
  _sonarqube_write_token_override "${slug}" "${dir}"
  _SONARQUBE_COMPOSE_FILE="${file}"
  _SONARQUBE_TOKEN_OVERRIDE="${token_file}"
}

# Newest release on the generic 1.x line. The 2026.x tags are Server-aligned
# aliases of the same releases, so following them would flip the pin between
# two version schemes on every update.
_sonarqube_latest_tag() {
  command -v curl >/dev/null 2>&1 || return 1
  curl -fsSL \
    "https://hub.docker.com/v2/repositories/sonarsource/sonarqube-mcp/tags?page_size=100&ordering=last_updated" \
    2>/dev/null |
    python3 -c '
import json, re, sys
try:
    tags = [r["name"] for r in json.load(sys.stdin).get("results", [])]
except Exception:
    sys.exit(1)
versions = [t for t in tags if re.fullmatch(r"1\.\d+\.\d+\.\d+", t)]
if not versions:
    sys.exit(1)
print(max(versions, key=lambda t: tuple(int(p) for p in t.split("."))))
'
}
