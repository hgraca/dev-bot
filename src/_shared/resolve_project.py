#!/usr/bin/env python3
"""Resolve a path to the registered devbot project that contains it, and read a
project-first config setting.

Reads the `projects` array from a global config (default
<DEV_BOT_ROOT>/.devbot.global.jsonc) and prints the longest registered project
path that contains the given path. When no registered project contains it, the
script prints the --default directory (resolved) when one is given, else
nothing.

Because registered project paths can be prefixes of one another (/a/b and
/a/b/c), the longest match wins; and a match requires a path-component
boundary, so /a/b never matches /a/bc.

With --setting it instead prints one effective config value: the project's
.devbot.project.jsonc first, then the global config, then --default. This is
the single implementation of that precedence — `_devbot_get_config` in
functions.sh calls this script, and the Python readers (project-for-path,
project-memory, search-memories) import `resolve_setting` directly. In a
session running in a registered polyrepo, a child project's own config is
skipped and the polyrepo's config answers instead (`workspace.type` excepted);
the session root is `--session-root`, else `DEV_BOT_PROJECT_ROOT` /
`DEV_BOT_SESSION_ROOT`, else the current directory. `--governing` prints the
project whose config governs a path.

Usage:
  resolve_project.py <path> [--config <global.jsonc>] [--default <dir>]
  resolve_project.py --dir-or-name <dir|name> [--config <global.jsonc>]
  resolve_project.py --governing <path> [--session-root <dir>]
                     [--config <global.jsonc>]
  resolve_project.py --setting <name> [--section <block>]
                     [--project-root <dir>] [--session-root <dir>]
                     [--config <global.jsonc>] [--default <value>]

--dir-or-name is the inverse lookup: a tool's path flag is fed here so it takes
either a directory or the last component of a registered project path. Exit 0
with the absolute path, 3 when nothing matches, 4 when the name is ambiguous.

Exit codes: 0 normally (a missing/unreadable config fails open to --default);
2 on a usage error; 3/4 from --dir-or-name as above.
"""

import argparse
import functools
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from read_jsonc import load_jsonc  # noqa: E402

# The devbot state directory a project gets when it states none. One constant
# for every reader that needs the fallback; functions.sh carries the same
# literal because bash cannot import it.
DEFAULT_DEVBOT_DIR = ".agents"


def default_config() -> str:
    """The machine-wide config: explicit override, else under the dev-bot root."""
    override = os.environ.get("DEV_BOT_GLOBAL_CONFIG")
    if override:
        return override
    root = os.environ.get("DEV_BOT_ROOT") or os.path.abspath(
        os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
    )
    return os.path.join(root, ".devbot.global.jsonc")


def resolve_project(target: str, projects: list) -> str:
    """Return the longest registered project path containing `target`, else ""."""
    t = os.path.realpath(target)
    best = ""
    best_len = -1
    for project in projects:
        if not isinstance(project, str) or not project:
            continue
        p = os.path.realpath(project)
        if (t == p or t.startswith(p + os.sep)) and len(p) > best_len:
            best = project
            best_len = len(p)
    return best


def resolve_dir_or_name(value: str, projects: list) -> tuple[str, list[str]]:
    """A directory's absolute path, or the registered project whose last
    component matches `value`. Returns `(resolved, candidates)`; several
    matches return no path, so the caller refuses."""
    if not value:
        return "", []
    expanded = os.path.expanduser(value)
    if os.path.isdir(expanded):
        # Abspath, not realpath: the caller's own path (through a symlink)
        # keeps naming the same checkout, and reports back as they passed it.
        return os.path.abspath(expanded), []
    # A value with a separator is a path, not a name: a missing directory must
    # fail as a missing directory, never match a registered project's basename.
    if os.sep in value or (os.altsep and os.altsep in value):
        return "", []
    matches = []
    seen = set()
    for project in projects:
        if not isinstance(project, str) or not project:
            continue
        if os.path.basename(os.path.normpath(project)) != value:
            continue
        absolute = os.path.abspath(os.path.expanduser(project))
        real = os.path.realpath(absolute)
        if real in seen:
            continue
        seen.add(real)
        matches.append(absolute)
    if len(matches) == 1:
        return matches[0], []
    return "", matches


def resolve_dir_arg(value: str, config_path: str = "") -> str:
    """A path flag's value as an absolute path; ValueError when it is neither a
    directory nor a unique registered project name (candidates listed). A
    removed registered project resolves to the missing path."""
    resolved, candidates = resolve_dir_or_name(
        value, load_projects(config_path or default_config())
    )
    if resolved:
        return resolved
    if candidates:
        raise ValueError(
            f"ambiguous project name '{value}' — "
            f"{len(candidates)} registered projects match:\n"
            + "\n".join(f"  {candidate}" for candidate in candidates)
        )
    if os.sep in value or (os.altsep and os.altsep in value):
        raise ValueError(f"no such project directory: {value}")
    raise ValueError(f"no such directory and no registered project name: '{value}'")


def resolve_flag(value: str, flag: str = "", config_path: str = "") -> str:
    """resolve_dir_arg, printing the reason and exiting 2 when it cannot."""
    try:
        return resolve_dir_arg(value, config_path)
    except ValueError as exc:
        label = f"{flag}: " if flag else ""
        print(f"ERROR: {label}{exc}", file=sys.stderr)
        raise SystemExit(2)


def resolve_name_if_needed(value: str, flag: str = "", config_path: str = "") -> str:
    """Resolve as a project name only when `value` is not a path, so a mistyped
    path keeps the caller's own not-a-directory message."""
    if not value:
        return value
    expanded = os.path.expanduser(value)
    if (
        os.path.isdir(expanded)
        or os.sep in value
        or (os.altsep and os.altsep in value)
    ):
        return value
    return resolve_flag(value, flag, config_path)


def load_projects(config_path: str) -> list[str]:
    """Load the `projects` array; a missing/unreadable config yields []."""
    try:
        data = load_jsonc(config_path)
    except Exception:
        return []
    if not isinstance(data, dict):
        return []
    projects = data.get("projects", [])
    return projects if isinstance(projects, list) else []


def _config_state(path: str):
    """(mtime_ns, size) of a config file — the cache key that notices an edit."""
    try:
        stat = os.stat(path)
    except OSError:
        return None
    return (stat.st_mtime_ns, stat.st_size)


@functools.lru_cache(maxsize=64)
def _cached_projects(config_path: str, state) -> tuple:
    return tuple(load_projects(config_path))


def projects_for(config_path: str) -> list[str]:
    """`load_projects` memoised per config-file state.

    The governing-project lookup reads the registry on every settings read, and
    every registry entry's config once per process; without the cache a
    memory resolve is quadratic in the registry size.
    """
    return list(_cached_projects(config_path, _config_state(config_path)))


def _read_key(config_path: str, name: str, section: str = ""):
    """One raw value from a config, or None when absent/unreadable.

    A malformed config is reported on stderr and treated as absent: the two
    callers (an MCP tool and a shell function) both log stderr, and a parse
    error must not read as "key missing" without a trace.
    """
    try:
        data = load_jsonc(config_path)
    except FileNotFoundError:
        return None
    except Exception as exc:  # noqa: BLE001 — a bad config must not abort a read
        print(f"WARNING: {config_path}: {exc}", file=sys.stderr)
        return None
    if section:
        data = data.get(section) if isinstance(data, dict) else None
    if not isinstance(data, dict) or name not in data:
        return None
    return data[name]


@functools.lru_cache(maxsize=512)
def _declares_polyrepo_cached(project_path: str, state) -> bool:
    value = _read_key(
        os.path.join(project_path, ".devbot.project.jsonc"), "type", "workspace"
    )
    return value == "polyrepo"


def _declares_polyrepo(project_path: str) -> bool:
    """Whether a project's OWN config declares `workspace.type: polyrepo`."""
    config = os.path.join(project_path, ".devbot.project.jsonc")
    return _declares_polyrepo_cached(project_path, _config_state(config))


def _session_root(explicit: str = "") -> str:
    """The directory the session runs in: explicit, then env, then cwd."""
    if explicit:
        return explicit
    for key in ("DEV_BOT_PROJECT_ROOT", "DEV_BOT_SESSION_ROOT"):
        value = os.environ.get(key)
        if value:
            return value
    return os.getcwd()


def session_polyrepo(config_path: str, session_root: str = "") -> str:
    """The registered polyrepo the session runs in, or "" when it is not one."""
    if not config_path:
        return ""
    projects = projects_for(config_path)
    if not projects:
        return ""
    owner = resolve_project(_session_root(session_root), projects)
    if owner and _declares_polyrepo(owner):
        return owner
    return ""


def polyrepo_for_child(
    project_root: str, config_path: str, session_root: str = ""
) -> str:
    """The polyrepo whose config governs `project_root` in this session, or "".

    Only a session running in a registered polyrepo governs children: every
    other registered project it works in loses its own `.devbot.project.jsonc`
    to the polyrepo's. A session launched in any other project — or outside
    every registered project — uses the target's own config.
    """
    if not project_root or not config_path:
        return ""
    polyrepo = session_polyrepo(config_path, session_root)
    if not polyrepo:
        return ""
    projects = projects_for(config_path)
    owner = resolve_project(project_root, projects)
    if not owner or _declares_polyrepo(owner):
        return ""
    if os.path.realpath(owner) == os.path.realpath(polyrepo):
        return ""
    return polyrepo


def governing_project(
    project_root: str, config_path: str, session_root: str = ""
) -> str:
    """The project whose config governs `project_root` in this session."""
    return polyrepo_for_child(project_root, config_path, session_root) or project_root


def resolve_setting(
    config_path: str | None = None,
    project_root: str = "",
    name: str = "",
    default=None,
    section: str = "",
    session_root: str = "",
):
    """Effective value of any config key — the one resolver for every setting.

    Scalars resolve project-first, then global, then `default`. Top-level maps
    (`modules`) merge per key, the governing project winning. `datasources` is
    the governing project's opt-in list: the global key is the machine-wide
    catalogue and never stands in for a project selection.

    `config_path` names the global config; `None` means `default_config()`, while
    `""` deliberately answers from the project config alone (no global fallback).

    The RAW value comes back — a bool stays a bool, a list a list — because
    callers disagree about what they need: `commit_memory` and `devbot_dir` are
    read as text by some and as booleans by others, and a string-only helper
    would turn `false` into `"False"` or drop it entirely.

    A project value that is an empty string falls through to the global one,
    matching the `-z` test the bash getter always used. `false` and `0` do NOT
    fall through: an explicit project `false` beating a global `true` is the
    commit_memory bug this precedence exists for.

    In a session running in a registered polyrepo, a child project's own config
    is skipped and the polyrepo's config answers instead — except
    `workspace.type` and the identity `project_name`, which stay the project's
    own.
    """
    if config_path is None:
        config_path = default_config()
    candidates = []
    if project_root:
        source = project_root
        own_key = (section == "workspace" and name == "type") or (
            not section and name == "project_name"
        )
        if not own_key:
            source = governing_project(project_root, config_path, session_root)
        candidates.append(os.path.join(source, ".devbot.project.jsonc"))
    if config_path:
        candidates.append(config_path)

    if not section and name == "datasources":
        if not project_root:
            return default
        value = _read_key(candidates[0], name)
        return value if isinstance(value, list) else default

    if not section and name == "modules":
        merged = {}
        found = False
        for candidate in reversed(candidates):
            value = _read_key(candidate, name)
            if isinstance(value, dict):
                merged.update(value)
                found = True
        return merged if found else default

    for candidate in candidates:
        value = _read_key(candidate, name, section)
        if value is not None and value != "":
            return value
    return default


def as_text(value) -> str:
    """Render a config value the way read_jsonc.py prints one.

    Strings print bare, everything else as JSON — so `false` stays `false` and
    a list keeps its brackets. Shell callers compare this text (`== "false"`),
    so the two readers must not disagree about the encoding.
    """
    if isinstance(value, str):
        return value
    if value is None:
        return ""
    return json.dumps(value)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "path", nargs="?", help="Path to resolve to a registered project"
    )
    parser.add_argument(
        "--config",
        default="",
        help="Global config (default: <DEV_BOT_ROOT>/.devbot.global.jsonc)",
    )
    parser.add_argument(
        "--default",
        default="",
        help="Printed when no project matches (path mode) or nothing is set (setting mode)",
    )
    parser.add_argument(
        "--dir-or-name",
        default="",
        metavar="VALUE",
        help=(
            "Resolve a directory or a registered project name to its absolute path "
            "(exit 3 when unknown, 4 when the name is ambiguous)"
        ),
    )
    parser.add_argument(
        "--governing",
        default="",
        metavar="PATH",
        help="Print the project whose config governs PATH (the polyrepo for a child)",
    )
    parser.add_argument(
        "--setting",
        default="",
        metavar="NAME",
        help="Print this config setting instead of resolving a project",
    )
    parser.add_argument(
        "--section",
        default="",
        help="With --setting: the top-level block the key lives in (e.g. workspace)",
    )
    parser.add_argument(
        "--project-root",
        default="",
        help="With --setting: the project whose .devbot.project.jsonc wins",
    )
    parser.add_argument(
        "--session-root",
        default="",
        help="The directory the session runs in (default: env, then cwd)",
    )
    args = parser.parse_args(argv)

    config_path = args.config or default_config()

    if args.governing:
        print(governing_project(args.governing, config_path, args.session_root))
        return 0

    if args.dir_or_name:
        if args.path:
            parser.error("--dir-or-name takes no path argument")
        resolved, candidates = resolve_dir_or_name(
            args.dir_or_name, load_projects(config_path)
        )
        if resolved:
            print(resolved)
            return 0
        if candidates:
            print(
                f"ERROR: ambiguous project name '{args.dir_or_name}' — "
                f"{len(candidates)} registered projects match:",
                file=sys.stderr,
            )
            for candidate in candidates:
                print(f"  {candidate}", file=sys.stderr)
            return 4
        if os.sep in args.dir_or_name or (
            os.altsep and os.altsep in args.dir_or_name
        ):
            print(
                f"ERROR: no such project directory: {args.dir_or_name}",
                file=sys.stderr,
            )
            return 3
        print(
            f"ERROR: no such directory and no registered project name: "
            f"'{args.dir_or_name}'",
            file=sys.stderr,
        )
        return 3

    if args.setting:
        if args.path:
            parser.error("--setting takes no path argument")
        value = resolve_setting(
            config_path,
            args.project_root,
            args.setting,
            args.default,
            args.section,
            args.session_root,
        )
        print(as_text(value))
        return 0

    if not args.path:
        parser.error("a path is required (or use --setting NAME)")

    projects = load_projects(config_path)
    match = resolve_project(args.path, projects)
    if match:
        print(match)
    elif args.default:
        print(os.path.realpath(args.default))
    else:
        print("")
    return 0


if __name__ == "__main__":
    sys.exit(main())
