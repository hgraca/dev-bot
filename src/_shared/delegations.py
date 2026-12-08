#!/usr/bin/env python3
"""Wall-clock duration of the subagent delegations a session made.

The harness already records this, so devbot reads its record instead of
instrumenting the task call a second time:

  * ``opencode-v2`` — child rows of the ``session_v2`` table
  * ``claudecode`` — the parent transcript's Task tool_use / tool_result pair

``opencode-v1`` is unsupported: it is being removed. An unknown or unset harness
yields no delegations rather than raising — the caller grades what it can.
"""

from __future__ import annotations

import glob
import json
import os
import re
import sqlite3
from datetime import datetime

HARNESS_ENV = "DEV_BOT_HARNESS"
OPENCODE_V2 = "opencode-v2"
CLAUDECODE = "claudecode"
UNKNOWN_SESSION = "unknown"

# The subagents devbot ships, and can therefore improve. The harness built-ins
# (explore, general) are delegated too, but grading them buys no lever.
FIRST_PARTY = frozenset({
    "architect",
    "critic",
    "designer",
    "developer",
    "expert",
    "po",
    "reviewer",
    "scout",
    "security",
    "tester",
})

CLAUDE_PROJECTS_ENV = "CLAUDE_PROJECTS_DIR"
DEFAULT_CLAUDE_PROJECTS = "~/.claude/projects"
OPENCODE_DB_ENV = "OPENCODE_DB_PATH"
# The launcher exports the harness name; every other caller has to read it from
# config, exactly as `session_lock.sh::_harness_name` does.
PROJECT_CONFIG = ".devbot.project.jsonc"
GLOBAL_CONFIG = ".devbot.global.jsonc"
KNOWN_HARNESSES = ("opencode", "opencode-v2", "claudecode")
# What this reader can actually read. opencode-v1 is a real harness but has no
# backend here (it is being removed), so it resolves to nothing and the caller
# warns instead of recording a blank duration that looks deliberate.
READABLE_HARNESSES = (OPENCODE_V2, CLAUDECODE)

TASK_TOOL = "task"
# The id becomes part of a glob: a path or wildcard must never select another
# transcript.
_SAFE_ID = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*$")


def normalise_agent(raw: object) -> str:
    """`devteam/reviewer` and `Reviewer` both name `reviewer`."""
    name = str(raw or "").strip().lower()
    return name.rsplit("/", 1)[-1] if name else ""


def first_party(raw: object) -> bool:
    return normalise_agent(raw) in FIRST_PARTY


def configured_harness(environ: dict[str, str], project_root: str | None = None) -> str:
    """Whatever the environment or the config names, readable or not.

    Kept apart from `resolve_harness` so the caller's warning can say which of
    the two happened: nothing named the harness, or the name given cannot be
    read. Reporting the second as the first sends an operator to check a
    variable that is already set.
    """
    explicit = (environ.get(HARNESS_ENV) or "").strip()
    if explicit:
        return explicit
    for path in _config_paths(environ, project_root):
        name = _config_harness(path)
        if name:
            return name
    return ""


def resolve_harness(environ: dict[str, str], project_root: str | None = None) -> str:
    """Which harness this shell is talking to, or "" when it cannot be told.

    `DEV_BOT_HARNESS` is exported by `start.sh` alone, so a harness process that
    was launched another way does not carry it. Fall back to the project's
    `harness` key, then the global one, exactly as `session_lock.sh` does.

    Only a harness this reader can actually read is returned: an `opencode`
    (v1) value is a real harness but an unsupported one, and answering with it
    would suppress the caller's warning while recording no duration at all.
    """
    named = configured_harness(environ, project_root)
    return named if named in READABLE_HARNESSES else ""


def _config_paths(environ: dict[str, str], project_root: str | None) -> list[str]:
    paths: list[str] = []
    root = (project_root or os.getcwd()).strip()
    if root:
        paths.append(os.path.join(root, PROJECT_CONFIG))
    install = (environ.get("DEV_BOT_ROOT") or "").strip()
    if install:
        paths.append(os.path.join(install, GLOBAL_CONFIG))
    return paths


def _config_harness(path: str) -> str:
    if not os.path.isfile(path):
        return ""
    try:
        from read_jsonc import load_jsonc
    except ImportError:  # pragma: no cover - the module ships beside this file
        return ""
    try:
        config = load_jsonc(path)
    except (OSError, ValueError):
        return ""
    name = str((config or {}).get("harness") or "").strip()
    return name if name in KNOWN_HARNESSES else ""


def for_session(
    session_id: str,
    harness: str | None = None,
    environ: dict[str, str] | None = None,
    project_root: str | None = None,
) -> list[dict[str, object]]:
    """Delegations made by `session_id`, oldest first, first-party only.

    Each entry is ``{"agent": str, "duration_s": int | None, "started": str | None}``.
    ``duration_s`` is None when the delegation never finished — a subagent still
    running, or one that was killed.
    """
    env = os.environ if environ is None else environ
    if not session_id or session_id == UNKNOWN_SESSION:
        return []
    kind = (harness or resolve_harness(env, project_root)).strip()
    if kind == OPENCODE_V2:
        found = _from_opencode_v2(session_id, env)
    elif kind == CLAUDECODE:
        found = _from_claudecode(session_id, env)
    else:
        return []
    return [entry for entry in found if first_party(entry["agent"])]


def _opencode_db_path(environ: dict[str, str]) -> str:
    """Mirror of `src/harnesses/opencode-v2/opencode_db.resolve_db_path`.

    Kept in step by test_delegations.py, which asserts the two agree: the skill
    script cannot import the harness module without coupling to the install tree.
    """
    explicit = (environ.get(OPENCODE_DB_ENV) or "").strip()
    if explicit:
        return explicit
    data_home = environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    return os.path.join(data_home, "opencode", "opencode.db")


def _iso(milliseconds: object) -> str | None:
    if not milliseconds:
        return None
    try:
        return datetime.fromtimestamp(float(milliseconds) / 1000.0).strftime(
            "%Y-%m-%d %H:%M:%S"
        )
    except (TypeError, ValueError, OSError):
        return None


def _seconds(began: object, ended: object) -> int | None:
    try:
        start, stop = float(began), float(ended)
    except (TypeError, ValueError):
        return None
    if stop < start:
        return None
    return int(round(stop - start))


def _from_opencode_v2(session_id: str, environ: dict[str, str]) -> list[dict[str, object]]:
    path = _opencode_db_path(environ)
    if not os.path.isfile(path):
        return []
    try:
        connection = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    except sqlite3.Error:
        return []
    try:
        rows = connection.execute(
            "select id, agent, time_created, time_idle, time_updated"
            " from session_v2 where parent_id = ?"
            # This table also holds migrated 1.x rows, which are not delegations
            # this reader can time. Same predicate as the stats adapter.
            " and (version like '2.%' or version like '0.0.0--%')"
            # id breaks a tie on time_created: parallel children can share the
            # millisecond, and the caller pairs grades positionally.
            " order by time_created, id",
            (session_id,),
        ).fetchall()
    except sqlite3.Error:
        return []
    finally:
        connection.close()
    found: list[dict[str, object]] = []
    for child_id, agent, created, idle, updated in rows:
        # time_idle marks the session going quiet; it is absent while the
        # subagent is still running, so the last update is the best fallback.
        ended = idle if idle is not None else updated
        # Both columns count milliseconds; _seconds() works in whole seconds.
        duration = None
        if created is not None and ended is not None:
            duration = _seconds(float(created) / 1000.0, float(ended) / 1000.0)
        found.append({
            "id": str(child_id or ""),
            "agent": normalise_agent(agent),
            "duration_s": duration,
            "started": _iso(created),
        })
    return found


def _claudecode_transcript(session_id: str, environ: dict[str, str]) -> str | None:
    if not _SAFE_ID.match(session_id or "") or ".." in session_id:
        return None
    root = os.path.expanduser(
        (environ.get(CLAUDE_PROJECTS_ENV) or "").strip() or DEFAULT_CLAUDE_PROJECTS
    )
    for pattern in (
        os.path.join(root, "*", f"{session_id}.jsonl"),
        os.path.join(root, "*", "**", f"{session_id}.jsonl"),
    ):
        matches = sorted(glob.glob(pattern, recursive=True))
        if matches:
            return matches[0]
    return None


def _parse_timestamp(raw: object) -> float | None:
    text = str(raw or "").strip()
    if not text:
        return None
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        return datetime.fromisoformat(text).timestamp()
    except ValueError:
        return None


def _entries(path: str):
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line:
                    continue
                try:
                    entry = json.loads(line)
                except ValueError:
                    continue
                if isinstance(entry, dict):
                    yield entry
    except OSError:
        return


def _content_blocks(entry: dict) -> list[dict]:
    message = entry.get("message")
    if not isinstance(message, dict):
        return []
    content = message.get("content")
    if not isinstance(content, list):
        return []
    return [block for block in content if isinstance(block, dict)]


def _from_claudecode(session_id: str, environ: dict[str, str]) -> list[dict[str, object]]:
    """Pair each Task tool_use with its tool_result; both carry a timestamp."""
    path = _claudecode_transcript(session_id, environ)
    if not path:
        return []
    pending: dict[str, tuple[str, float | None]] = {}
    # Sorted by start, not by completion: parallel Task calls finish in any
    # order, and the caller pairs a grade positionally.
    paired: list[tuple[float, str, str, int | None]] = []
    for entry in _entries(path):
        stamp = _parse_timestamp(entry.get("timestamp"))
        for block in _content_blocks(entry):
            kind = block.get("type")
            if kind == "tool_use" and str(block.get("name") or "").lower() == TASK_TOOL:
                agent = normalise_agent((block.get("input") or {}).get("subagent_type"))
                pending[str(block.get("id") or "")] = (agent, stamp)
            elif kind == "tool_result":
                call_id = str(block.get("tool_use_id") or "")
                begun = pending.pop(call_id, None)
                if begun is None:
                    continue
                agent, start = begun
                if start is None:
                    continue
                duration = None if stamp is None else _seconds(start, stamp)
                paired.append((start, agent, call_id, duration))
    paired.sort()
    # A delegation that never returned stays out: it has no duration to record,
    # and its grade would arrive before the work it describes.
    return [
        {
            "id": call_id,
            "agent": agent,
            "duration_s": duration,
            "started": _iso(start * 1000.0),
        }
        for start, agent, call_id, duration in paired
    ]
