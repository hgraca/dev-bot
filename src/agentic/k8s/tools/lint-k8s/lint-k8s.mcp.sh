#!/usr/bin/env bash
# ---
# description: Audit Kubernetes, Kustomize, or Helm manifests using kubeconform (schema validation) and kube-linter (best practices)
# ---
# =============================================================================
# src/agentic/k8s/tools/lint-k8s/lint-k8s.mcp.sh
# Audit Kubernetes, Kustomize, or Helm manifests using kubeconform
# (schema validation) and kube-linter (best practices).
#
# Usage:
#   lint-k8s.mcp.sh <path>                    # file or directory
#   lint-k8s.mcp.sh <project-name>            # a registered project's root
#   lint-k8s.mcp.sh --json <path>             # JSON output
#   lint-k8s.mcp.sh --schema <location> <path> # kubeconform schema override
#
# Parameters:
# - path (string, required): file or directory path containing YAML/YML manifests,
#   or a registered project name (resolved through the global config's `projects`)
# - schema (string, optional): kubeconform schema location override (e.g., 'default', 'kubernetes')
# - format (string, optional): 'text' (default), 'json' or 'markdown'
# - changed (flag): lint only manifests changed against --base (default HEAD)
#
# CRDs and other kinds without a bundled schema are skipped, not failed: they
# were the dominant source of false errors on real repositories.
#
# Exit code: text and markdown modes exit 1 when kubeconform rejects a
# manifest or kube-linter fails; --json exits 0 once a report is produced
# (preflight failures exit non-zero) — read kubeconform.valid there.
# kube-linter policy findings never fail the run.
# =============================================================================

set -euo pipefail

# Script's real dir: tools are symlinked into .opencode/tools.
_SOURCE="${BASH_SOURCE[0]}"
while [[ -L "${_SOURCE}" ]]; do
  _DIR="$(cd -P "$(dirname "${_SOURCE}")" && pwd)"
  _SOURCE="$(readlink "${_SOURCE}")"
  [[ "${_SOURCE}" != /* ]] && _SOURCE="${_DIR}/${_SOURCE}"
done
SCRIPT_DIR="$(cd -P "$(dirname "${_SOURCE}")" && pwd)"
RESOLVE_PROJECT="${SCRIPT_DIR}/../../../../_shared/resolve_project.py"

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"lint-k8s","description":"Audit Kubernetes, Kustomize, or Helm manifests using kubeconform (schema validation) and kube-linter (best practices). Skips kinds with no bundled schema (CRDs) unless --schema is explicit. --json exits 0 once a report is produced (preflight failures exit non-zero; read kubeconform.valid); text/markdown exit 1 on schema or kube-linter-run errors.","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI args: <path|project-name> [--json] [--format text|json|markdown] [--schema <location>] [--changed] [--base <ref>]"}},"required":["args"]}}
JSON
    exit 0
    ;;
esac

# ── Find binary ──────────────────────────────────────────────────────────────

_find_bin() {
  local name="$1"
  for dir in "$HOME/.local/bin" "/usr/local/bin" "/usr/bin"; do
    [[ -x "$dir/$name" ]] && echo "$dir/$name" && return 0
  done
  command -v "$name" 2>/dev/null || true
}

# _run_with_timeout <seconds> <cmd...>
# `timeout` is GNU coreutils and is not available on macOS by default — fall
# back to `gtimeout` (coreutils) and finally to running without a timeout.
_run_with_timeout() {
  local seconds="$1"; shift
  if command -v timeout >/dev/null 2>&1; then
    timeout "$seconds" "$@"
  elif command -v gtimeout >/dev/null 2>&1; then
    gtimeout "$seconds" "$@"
  else
    "$@"
  fi
}

# ── Gather manifests ─────────────────────────────────────────────────────────

# True when the file looks like a Kubernetes manifest — it contains an
# `apiVersion` key and a `kind` key (tolerating JSON's quoted keys). Directory
# sweeps gather only manifest-looking files; anything else (config files,
# editor/tool caches) would otherwise make kubeconform report a "missing
# 'kind' key" error for every non-manifest file (audit-48 N5). An explicitly
# passed file is still linted as-is — a mistaken explicit target stays loud.
_is_manifest() {
  local file="$1"
  grep -Eq '(^|[^[:alnum:]_-])apiVersion"?[[:space:]]*:' "$file" 2>/dev/null \
    && grep -Eq '(^|[^[:alnum:]_-])kind"?[[:space:]]*:' "$file" 2>/dev/null
}

_gather_files() {
  local path="$1"
  if [[ -f "$path" ]]; then
    [[ "$path" =~ \.(ya?ml|json)$ ]] && echo "$path"
  elif [[ -d "$path" ]]; then
    local f
    while IFS= read -r f; do
      [[ -n "$f" ]] && _is_manifest "$f" && echo "$f"
    done < <(find "$path" -type f \( -name "*.yml" -o -name "*.yaml" -o -name "*.json" \) \
      ! -path "*/.git/*" ! -path "*/node_modules/*" ! -path "*/.terraform/*" 2>/dev/null)
  fi
}

# ── Parse args ───────────────────────────────────────────────────────────────

FORMAT="text"
SCHEMA=""
CHANGED=false
BASE="HEAD"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --json|-j)   FORMAT="json"; shift ;;
    --markdown)  FORMAT="markdown"; shift ;;
    --schema|-s) SCHEMA="$2"; shift 2 ;;
    --changed)   CHANGED=true; shift ;;
    --base)
      if [[ $# -lt 2 ]]; then
        echo "ERROR: --base requires a git ref" >&2
        exit 2
      fi
      BASE="$2"; shift 2
      ;;
    --base=*)    BASE="${1#--base=}"; shift ;;
    --*)         shift ;; # unknown flags passed through
    -*)          shift ;;
    *)           if [[ -z "${TARGET:-}" ]]; then TARGET="$1"; fi; shift ;;
  esac
done
TARGET="${TARGET:-.}"

# A bare word that is not a path may name a registered project; the resolver
# reports its own unknown/ambiguous error.
if [[ ! -e "$TARGET" && "$TARGET" != */* ]]; then
  if ! resolved="$(python3 "${RESOLVE_PROJECT}" --dir-or-name "$TARGET")"; then
    exit 2
  fi
  TARGET="$resolved"
fi

if [[ ! -e "$TARGET" ]]; then
  echo "lint-k8s: path not found: $TARGET" >&2
  exit 1
fi

# ── Find tools ───────────────────────────────────────────────────────────────

KUBECONFORM=$(_find_bin "kubeconform")
KUBELINTER=$(_find_bin "kube-linter")

if [[ -z "$KUBECONFORM" || -z "$KUBELINTER" ]]; then
  echo "lint-k8s: kubeconform or kube-linter not found. Install them:" >&2
  echo "  brew install kubeconform kube-linter" >&2
  exit 1
fi

# kubeconform args shared by both output modes. The --schema CLI flag maps to
# kubeconform's -schema-location (shellcheck SC2034: SCHEMA was parsed above
# but never reached kubeconform).
# Missing schema is the normal state for CRDs (ArgoCD Applications,
# ExternalSecrets, ...). Failing on it buried the schema the repo actually has.
# An explicit --schema is different: the operator named a schema set, so a
# manifest that cannot resolve against it stays loud.
KC_ARGS=(-summary)
if [[ -n "$SCHEMA" ]]; then
  KC_ARGS+=(-schema-location "$SCHEMA")
else
  KC_ARGS+=(-ignore-missing-schemas)
fi

# ── Run linters ──────────────────────────────────────────────────────────────

FILES=()
while IFS= read -r f; do
  [[ -n "$f" ]] && FILES+=("$f")
done < <(_gather_files "$TARGET")

if [[ "$CHANGED" == "true" ]]; then
  # Resolve the repository from the target (a file targets its directory).
  repo_dir="$TARGET"
  [[ -f "$repo_dir" ]] && repo_dir="$(dirname "$repo_dir")"
  repo_root="$(git -C "$repo_dir" rev-parse --show-toplevel 2>/dev/null || true)"
  if [[ -z "$repo_root" ]]; then
    echo "ERROR: --changed requires a target inside a git repository" >&2
    exit 2
  fi
  if [[ "$BASE" == -* ]] || ! git -C "$repo_root" rev-parse --verify --quiet "${BASE}^{commit}" >/dev/null; then
    echo "ERROR: --base does not name a commit: $BASE" >&2
    exit 2
  fi
  changed_list="$(mktemp)"
  {
    git -C "$repo_root" -c core.quotepath=false diff --name-only --diff-filter=ACMRT "$BASE" -- 2>/dev/null || true
    git -C "$repo_root" -c core.quotepath=false ls-files --others --exclude-standard 2>/dev/null || true
  } | sort -u > "$changed_list"
  filtered=()
  for f in "${FILES[@]}"; do
    f_abs="$(cd "$(dirname "$f")" && pwd -P)/$(basename "$f")"
    rel="${f_abs#"$repo_root"/}"
    rel="${rel#./}"
    while IFS= read -r changed; do
      [[ -z "$changed" ]] && continue
      if [[ "$rel" == "$changed" ]]; then
        filtered+=("$f")
        break
      fi
    done < "$changed_list"
  done
  rm -f "$changed_list"
  FILES=("${filtered[@]}")
  if [[ ${#FILES[@]} -eq 0 ]]; then
    if [[ "$FORMAT" == "json" ]]; then
      printf '{"path":"%s","files":0,"changed":true,"kubeconform":{"valid":true,"summary":"all valid"},"kubelinter":{"report":{"Reports":[],"Summary":{"TotalViolations":0,"FilesWithViolations":0,"TotalFilesScanned":0}}}}\n' "$TARGET"
    else
      echo "lint-k8s: no changed Kubernetes manifests against $BASE in $TARGET"
    fi
    exit 0
  fi
fi

if [[ ${#FILES[@]} -eq 0 ]]; then
  echo "lint-k8s: no Kubernetes manifests found in $TARGET (sweeps gather only YAML/JSON files containing an apiVersion and a kind key)" >&2
  exit 1
fi

if [[ "$FORMAT" == "json" ]]; then
  # JSON output
  echo "{"
  echo '  "path": "'"$TARGET"'",'
  echo '  "files": '"${#FILES[@]}"','
  echo '  "changed": '"$CHANGED"','
  echo '  "kubeconform": {'

  KC_VALID=true
  KC_OUTPUT=""
  for f in "${FILES[@]}"; do
    result=$(_run_with_timeout 30 "$KUBECONFORM" "${KC_ARGS[@]}" "$f" 2>&1) || { KC_VALID=false; KC_OUTPUT+="$result"$'\n'; }
  done
  if [[ -z "$KC_OUTPUT" ]]; then
    KC_SUMMARY="all valid"
  else
    KC_SUMMARY="found issues"
  fi
  echo '    "valid": '$KC_VALID','
  echo '    "summary": "'"$KC_SUMMARY"'"'
  echo '  },'
  echo '  "kubelinter": {'

  # exit 1 is policy findings; 2+ or non-JSON output is an operational failure.
  KL_RC=0
  KL_OUTPUT=$("$KUBELINTER" lint "${FILES[@]}" --format json 2>/dev/null) || KL_RC=$?
  KL_ERROR=""
  if (( KL_RC > 1 )) || ! printf '%s' "$KL_OUTPUT" \
    | python3 -c 'import json,sys; json.load(sys.stdin)' 2>/dev/null; then
    KL_ERROR="kube-linter failed (exit $KL_RC)"
    KL_OUTPUT='{"Reports":[],"Summary":{"TotalViolations":0,"FilesWithViolations":0,"TotalFilesScanned":0}}'
  fi
  if [[ -n "$KL_ERROR" ]]; then
    echo '    "error": "'"$KL_ERROR"'",'
  fi
  echo '    "report": '"$KL_OUTPUT"
  echo '  }'
  echo "}"
  # JSON stays clean: the runner wraps a non-zero exit as an error string.
else
  # Text/markdown output
  manifest_note=""
  [[ "$CHANGED" == "true" ]] && manifest_note=" changed against $BASE"
  echo "lint-k8s: ${#FILES[@]} manifest(s)${manifest_note}"
  if [[ "$FORMAT" == "markdown" ]]; then
    echo "## kubeconform"
    echo '```'
  else
    echo "--- kubeconform ---"
  fi

  KC_ERRORS=0
  for f in "${FILES[@]}"; do
    "$KUBECONFORM" "${KC_ARGS[@]}" "$f" 2>&1 || { KC_ERRORS=$((KC_ERRORS + 1)); }
  done
  [[ $KC_ERRORS -eq 0 ]] && echo "All valid"

  if [[ "$FORMAT" == "markdown" ]]; then
    echo '```'
    echo "## kube-linter"
    echo '```'
  else
    echo "--- kube-linter ---"
  fi

  KL_TEXT_RC=0
  "$KUBELINTER" lint "${FILES[@]}" 2>&1 || KL_TEXT_RC=$?

  if [[ "$FORMAT" == "markdown" ]]; then
    echo '```'
  fi
  # Text/markdown gates on kubeconform; kube-linter findings are advisory.
  [[ $KC_ERRORS -eq 0 ]] || exit 1
  if (( KL_TEXT_RC > 1 )); then
    echo "kube-linter failed (exit $KL_TEXT_RC)" >&2
    exit 1
  fi
fi
