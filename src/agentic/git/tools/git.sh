#!/usr/bin/env bash
# =============================================================================
# src/agentic/git/tools/git.sh
#
# Shared plumbing for the git module's release tooling. Sourced by `tag.mcp.sh`
# (the git half) and `release.mcp.sh` (the GitHub half); it defines helpers only
# and has no side effects — the sourcing tool owns `set -euo pipefail`.
#
# GATE: Linux and macOS. bash >= 5.2, no GNU-only tools (no readlink -f,
# no sed -i, no sort -V); git's own --sort is used for version ordering.
# Needs git >= 2.23 (`git switch`), and >= 2.18 for `git ls-remote --sort`.
# =============================================================================

# shellcheck disable=SC2034  # library: its shared vars are consumed by the sourcing tools
DEFAULT_REMOTE="origin"
RELEASE_GH="${RELEASE_GH:-gh}"

_fatal() { echo "FATAL: $*" >&2; exit 1; }
_error() { echo "ERROR: $*" >&2; }
_warn() { echo "WARN: $*" >&2; }

# ── git plumbing helpers ─────────────────────────────────────────────────────

# Newest *version-shaped* tag on a remote, version-sorted by git itself. The
# shape rule lives in `_normalise_version` alone and is applied per candidate,
# so a major-zero repo's four-part tags and a stable repo's three-part tags are
# both recognised without a second copy of the rule here. Non-version tags
# (`nightly`, a date) are ignored: bumping one would silently produce a release
# named `nightly.1.0`. Annotated tags emit a peeled `^{}` ref alongside the real
# one — that must be filtered, or the ref reads back as `1.5.0^{}`.
_last_remote_tag() {
  local remote="$1" tag candidates
  candidates="$(git ls-remote --tags --sort=-v:refname "${remote}" 2>/dev/null \
    | sed -n 's#.*refs/tags/##p' \
    | grep -v '\^{}$' \
    | grep -E '^[0-9]+(\.[0-9]+)+$' || true)"
  [[ -n "${candidates}" ]] || return 0
  while IFS= read -r tag; do
    if _normalise_version "${tag}" >/dev/null 2>&1; then
      printf '%s\n' "${tag}"
      return 0
    fi
  done <<<"${candidates}"
}

# The sha of the tag ref on the destination a push would reach. `ls-remote` on
# the remote name reads the fetch URL, so a remote with a separate pushurl would
# be validated in one repository and released in another.
_remote_tag_sha() { # <remote> <version>
  local remote="$1" version="$2" url
  url="$(git remote get-url --push "${remote}" 2>/dev/null || printf '%s' "${remote}")"
  git ls-remote --tags "${url}" "refs/tags/${version}" 2>/dev/null     | awk -v ref="refs/tags/${version}" '$2 == ref { print $1; exit }'
}

_tag_exists_on_remote() {
  [[ -n "$(_remote_tag_sha "$1" "$2")" ]]
}

_tag_exists_locally() {
  git rev-parse --verify --quiet "refs/tags/$1" >/dev/null 2>&1
}

# Version shapes. A stable release has three components (X.Y.Z; X.Y normalises
# to X.Y.0). An unstable one is marked by a leading zero and has four
# (0.X.Y.Z), whose last three components behave as major.minor.patch — the
# leading zero only records that the release is still unstable. Only digits and
# dots are allowed; anything else, or any other component count, is not a
# version.
_normalise_version() {
  local value="$1" major minor third fourth extra
  case "${value}" in
    '' | *[!0-9.]* | .* | *. | *..*) return 1 ;;
  esac
  # `read` folds everything past the named fields into the last one, so a fifth
  # component (or a malformed one) leaves `extra` set.
  IFS=. read -r major minor third fourth extra <<<"${value}"
  [[ -z "${extra}" ]] || return 1
  if [[ -z "${fourth}" ]]; then
    [[ -n "${minor}" && "${major}" != "0" ]] || return 1
    if [[ -z "${third}" ]]; then
      printf '%s.%s.0\n' "${major}" "${minor}"
    else
      printf '%s.%s.%s\n' "${major}" "${minor}" "${third}"
    fi
    return 0
  fi
  [[ "${major}" == "0" && -n "${minor}" && -n "${third}" ]] || return 1
  printf '%s\n' "${value}"
}

# Next minor: X.Y.Z → X.(Y+1).0, and for the unstable shape 0.X.Y.Z →
# 0.X.(Y+1).0.
_bump_minor() {
  local normalised major minor third fourth
  normalised="$(_normalise_version "$1")" || return 1
  IFS=. read -r major minor third fourth <<<"${normalised}"
  if [[ "${major}" == "0" ]]; then
    printf '0.%s.%s.0\n' "${minor}" "$((10#${third} + 1))"
  else
    printf '%s.%s.0\n' "${major}" "$((10#${minor} + 1))"
  fi
}

# Next major: X.Y.Z → (X+1).0.0, and for the unstable shape 0.X.Y.Z →
# 0.(X+1).0.0 — the leading zero only marks the release unstable, so the major
# is the second component there, not the first.
_bump_major() {
  local normalised major minor third fourth
  normalised="$(_normalise_version "$1")" || return 1
  IFS=. read -r major minor third fourth <<<"${normalised}"
  if [[ "${major}" == "0" ]]; then
    printf '0.%s.0.0\n' "$((10#${minor} + 1))"
  else
    printf '%s.0.0\n' "$((10#${major} + 1))"
  fi
}

# Next patch: the last component moves — X.Y.Z → X.Y.(Z+1), 0.X.Y.Z →
# 0.X.Y.(Z+1).
_bump_patch() {
  local normalised major minor third fourth
  normalised="$(_normalise_version "$1")" || return 1
  IFS=. read -r major minor third fourth <<<"${normalised}"
  if [[ "${major}" == "0" ]]; then
    printf '0.%s.%s.%s\n' "${minor}" "${third}" "$((10#${fourth} + 1))"
  else
    printf '%s.%s.%s\n' "${major}" "${minor}" "$((10#${third} + 1))"
  fi
}

# Conventional Commit headers, in the shape the forensics parser reads
# (`<type>(<scope>) <TICKET>!: subject`): the ticket token sits between the
# scope and the colon, so it must not hide the breaking marker or the type.
_CONV_BREAKING='^[a-z]+(\([^)]*\))?([[:space:]]+[A-Z][A-Z0-9]*-[0-9]+)?!:'
_CONV_FEAT='^feat(\([^)]*\))?([[:space:]]+[A-Z][A-Z0-9]*-[0-9]+)?:'

# The strongest Conventional Commits signal in a revision range:
# `<kind>\t<sha>\t<subject>`, newest-first within a kind. A type/scope ending
# in an exclamation mark, or a `BREAKING CHANGE:`/`BREAKING-CHANGE:` footer, is
# major; a `feat` is minor; every other commit is patch. Merge commits carry no
# signal of their own and would only add a subject that never matches.
_conventional_bump() { # <range>
  local range="$1" sha subject kind minor_line="" patch_line=""
  while IFS=$'\t' read -r sha subject; do
    kind="patch"
    if [[ "${subject}" =~ ${_CONV_BREAKING} ]]; then
      kind="major"
    # The footer needs the whole body, so it is read only when the subject is
    # quiet. `grep` on a here-string: piping `git log` into `grep -q` would
    # SIGPIPE the log, and pipefail would then call a match a failure.
    elif grep -qE '^BREAKING[ -]CHANGE:' <<<"$(git log -1 --format=%b "${sha}")"; then
      kind="major"
    elif [[ "${subject}" =~ ${_CONV_FEAT} ]]; then
      kind="minor"
    fi
    case "${kind}" in
      major)
        printf 'major\t%s\t%s\n' "${sha}" "${subject}"
        return 0
        ;;
      minor) [[ -n "${minor_line}" ]] || minor_line="minor"$'\t'"${sha}"$'\t'"${subject}" ;;
      *) [[ -n "${patch_line}" ]] || patch_line="patch"$'\t'"${sha}"$'\t'"${subject}" ;;
    esac
  done < <(git log --no-merges --format='%H%x09%s' "${range}")
  printf '%s\n' "${minor_line:-${patch_line}}"
}

# The tag's commit is what makes the range readable: `ls-remote` answers with a
# sha, not with the commits behind it, so a tag the checkout never fetched
# cannot be classified and guessing would fake a deliberate bump.
_assert_tag_fetched() { # <tag> <remote>
  git rev-parse --verify --quiet "refs/tags/$1^{commit}" >/dev/null 2>&1 \
    || _fatal "tag $1 is not in this checkout — run 'git fetch --tags $2' to read the commits since it"
}

# Read-only: resolves the default branch without writing
# refs/remotes/origin/HEAD. Mutating subcommands refresh the remote-tracking
# HEAD themselves before calling this — `plan` is advertised as side-effect free
# and must stay that way.
_default_branch() {
  local ref
  ref="$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  if [[ -n "${ref}" ]]; then
    printf '%s\n' "${ref#origin/}"
  else
    printf 'main\n'
  fi
}

# The ref the release compares the source branch against: the remote-tracking
# default branch once it exists (what `merge` will integrate), else the local
# one. Read-only — safe for `plan`.
_default_base_ref() {
  if git rev-parse --verify --quiet "refs/remotes/origin/$1" >/dev/null; then
    printf 'origin/%s\n' "$1"
  else
    printf '%s\n' "$1"
  fi
}

# Subjects of the fixup/squash/amend! commits on <source> that are not yet on
# <base> — the corrections a release folds into their targets. Empty when there
# are none.
_fixup_subjects() {
  git log --format='%s' "$1..$2" 2>/dev/null \
    | grep -E '^(fixup|squash|amend)!' || true
}

_fixup_count() {
  local subjects
  subjects="$(_fixup_subjects "$1" "$2")"
  if [[ -z "${subjects}" ]]; then
    printf '0\n'
  else
    printf '%s\n' "${subjects}" | grep -c .
  fi
}

# Paths under the project's memory vault in <base>..<source> — precisely
# `<devbot_dir>/memory/`, so an unrelated `docs/memory/reference/` never
# matches. A vault commit is an ordinary commit, so the subject grep above
# cannot see it; this is the only check that catches one before a merge
# publishes it to the default branch.
_vault_paths() {
  local base="$1" source="$2" devbot_dir="${3:-.agents}"
  # Fail closed: an unresolvable base means the range proves nothing, and
  # treating it as empty would let a vault commit through.
  if ! git rev-parse --verify --quiet "${base}^{commit}" >/dev/null; then
    echo "vault guard: base ref '${base}' is unavailable" >&2
    return 2
  fi
  # `.` is a valid devbot_dir: git then emits `memory/...`, not `./memory/...`.
  # An absolute value is rejected before trimming, so `/` cannot become the
  # repo-root vault while the resolver places it at `/memory`.
  if [[ "${devbot_dir}" == /* ]]; then
    echo "vault guard: absolute devbot_dir '${devbot_dir}'" >&2
    return 2
  fi
  case "${devbot_dir}" in
    . | ./) devbot_dir="" ;;
    ./*) devbot_dir="${devbot_dir#./}" ;;
  esac
  # A trailing separator is valid config (`.dev/`) but would build `.dev//memory/`.
  while [[ "${devbot_dir}" == */ ]]; do devbot_dir="${devbot_dir%/}"; done
  # Interior `.`/`..` or a doubled separator cannot be matched against git's
  # canonical paths; fail closed rather than search for a path git never prints.
  if [[ "${devbot_dir}" == *"//"* || "/${devbot_dir}/" == *"/./"* || "/${devbot_dir}/" == *"/../"* ]]; then
    echo "vault guard: non-canonical devbot_dir '${devbot_dir}'" >&2
    return 2
  fi
  local prefix="memory/"
  [[ -z "${devbot_dir}" ]] || prefix="${devbot_dir}/memory/"
  # Commit-level path history: a net tree diff misses a vault file added then
  # deleted in a later commit. Merge commits contribute only their conflict
  # resolutions (`--cc`), never the default-branch changes they bring along.
  # Every read is status-checked: an unreadable object must not look clean.
  local paths merges merge
  if ! paths="$(git -c core.quotePath=false log --format= --name-only "${base}..${source}")"; then
    echo "vault guard: cannot read '${base}..${source}'" >&2
    return 2
  fi
  if ! merges="$(git log --merges --format='%H' "${base}..${source}")"; then
    echo "vault guard: cannot read merges in '${base}..${source}'" >&2
    return 2
  fi
  # Git C-quotes paths with control characters (a newline in a name), so the
  # prefix test cannot see them; refuse rather than report the range as clean.
  if printf '%s\n' "${paths}" | grep '^"' >/dev/null; then
    echo "vault guard: git quoted a path in '${base}..${source}' — refusing to guess" >&2
    return 2
  fi
  while IFS= read -r merge; do
    [[ -n "${merge}" ]] || continue
    if ! paths="${paths}
$(git -c core.quotePath=false show --cc --name-only --format= "${merge}")"; then
      echo "vault guard: cannot read merge '${merge}'" >&2
      return 2
    fi
  done <<< "${merges}"
  if printf '%s\n' "${paths}" | grep '^"' >/dev/null; then
    echo "vault guard: git quoted a path in a merge of '${base}..${source}' — refusing to guess" >&2
    return 2
  fi
  # An awk failure must not look like a clean range: print the matches and let
  # this pipeline's status reach the caller, which treats non-zero as fatal.
  # ENVIRON, not -v: `-v` would interpret backslash escapes in the prefix.
  # Also match any dot-rooted state dir: an older `<dir>/memory` commit from a
  # previous devbot_dir setting must not slip past the currently configured one.
  printf '%s\n' "${paths}" \
    | VAULT_PREFIX="${prefix}" awk '
        index($0, ENVIRON["VAULT_PREFIX"]) == 1 { print; next }
        $0 ~ /^\.[^\/]+(\/[^\/]+)*\/memory\/(active|latent|thinking|work|reference)\// { print }
      '
}

# Folds every fixup/squash/amend! commit not yet on the default branch into its
# target, so a release tag never freezes a commit that only ever corrected an
# earlier one. No fixups means no rebase — the branch's commit ids survive.
# On failure the rebase is aborted and the branch is left as it was.
_squash_fixups() {
  local source="$1" default_branch="$2" base="${3:-}" count pre_sha
  [[ -n "${base}" ]] || base="$(_default_base_ref "${default_branch}")"
  count="$(_fixup_count "${base}" "${source}")"
  [[ "${count}" -gt 0 ]] || return 0

  pre_sha="$(git rev-parse "${source}")"
  if ! GIT_SEQUENCE_EDITOR=: git rebase --quiet --interactive --autosquash "${base}" >/dev/null; then
    git rebase --abort >/dev/null 2>&1 || true
    _fatal "merge: could not squash the fixup commits on '${source}'"
  fi

  # Autosquash leaves a fixup whose target subject does not match as a normal
  # commit; a successful rebase is not proof that none remain. Put the branch
  # back before failing so a refused merge leaves no rewritten history behind.
  local remaining
  remaining="$(_fixup_subjects "${base}" "${source}")"
  if [[ -n "${remaining}" ]]; then
    git reset --hard "${pre_sha}" >/dev/null 2>&1 || true
    _fatal "merge: autosquash left unmatched fixup commits on '${source}':
$(printf '%s\n' "${remaining}" | head -5)"
  fi

  printf 'squashed %s fixup commit(s) on %s\n' "${count}" "${source}"
}

# "host path" for a remote URL, empty when the URL names no repository (a local
# path remote has no host and therefore no slug).
_url_parts() {
  local url="$1" host path

  case "${url}" in
    *://*)
      url="${url#*://}"
      url="${url#*@}"
      case "${url}" in
        */*)
          host="${url%%/*}"
          path="${url#*/}"
          ;;
        *) return 0 ;;
      esac
      ;;
    *@*:*)
      url="${url#*@}"
      case "${url}" in
        *:*)
          host="${url%%:*}"
          path="${url#*:}"
          ;;
        *) return 0 ;;
      esac
      ;;
    *) return 0 ;;
  esac

  host="${host%%:*}"
  # A scheme with no host (file://) names no repository, so it has no slug.
  [[ -n "${host}" ]] || return 0
  path="${path%.git}"
  [[ "${path}" == */* ]] || return 0
  printf '%s %s\n' "${host}" "${path}"
}

# "host path" for a configured remote, through its identity URL: `remote get-url`
# applies insteadOf rewrites, which are transport, not repository identity.
_remote_parts() {
  local url
  url="$(git config --get-all "remote.$1.url" 2>/dev/null | head -n1 || git remote get-url "$1" 2>/dev/null || true)"
  [[ -n "${url}" ]] || return 0
  _url_parts "${url}"
}

_remote_slug() {
  local host slug
  read -r host slug < <(_remote_parts "$1") || true
  printf '%s\n' "${slug:-}"
}

_remote_supports_releases() {
  local host slug
  read -r host slug < <(_remote_parts "$1") || true
  [[ "${host}" == "github.com" ]] || return 1
  command -v "${RELEASE_GH}" >/dev/null 2>&1 || return 1
  return 0
}

# ── argument parsing ─────────────────────────────────────────────────────────

# Sets: VERSION, NOTES, REMOTES, SOURCE, DEFAULT_BRANCH (all optional).
# $1 is the subcommand name, used in error messages.
_parse_common() {
  local sub="$1"
  shift
  VERSION=""
  NOTES=""
  REMOTES=""
  SOURCE=""
  DEFAULT_BRANCH=""
  REF=""
  TAG_ONLY=0
  REUSE_TAG=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --version)
        [[ $# -ge 2 ]] || _fatal "$1 needs a value"
        VERSION="$2"
        shift 2
        ;;
      --notes-file)
        [[ $# -ge 2 ]] || _fatal "$1 needs a value"
        NOTES="$2"
        shift 2
        ;;
      --remotes)
        [[ $# -ge 2 ]] || _fatal "$1 needs a value"
        REMOTES="$2"
        shift 2
        ;;
      --source)
        [[ $# -ge 2 ]] || _fatal "$1 needs a value"
        SOURCE="$2"
        shift 2
        ;;
      --default | --branch)
        [[ $# -ge 2 ]] || _fatal "$1 needs a value"
        DEFAULT_BRANCH="$2"
        shift 2
        ;;
      --ref)
        [[ $# -ge 2 ]] || _fatal "$1 needs a value"
        REF="$2"
        shift 2
        ;;
      --tag-only)
        TAG_ONLY=1
        shift
        ;;
      --reuse-tag)
        REUSE_TAG=1
        shift
        ;;
      *)
        _fatal "$sub: unknown argument '$1'"
        ;;
    esac
  done
}

_remotes_to_use() {
  if [[ -n "${REMOTES}" ]]; then
    local r out=""
    for r in ${REMOTES//,/ }; do out="${out} ${r}"; done
    printf '%s\n' "${out# }"
  else
    git remote
  fi
}

# $1 is the subcommand name, used in error messages.
_resolve_version() {
  local sub="$1"
  shift
  [[ -n "${VERSION}" ]] || _fatal "$sub: --version is required"
  local normalised
  normalised="$(_normalise_version "${VERSION}")" || _fatal "not a valid version: '${VERSION}' (expected X.Y or X.Y.Z, or X.Y.Z.W when the major is 0)"
  printf '%s\n' "${normalised}"
}
