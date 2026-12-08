#!/usr/bin/env python3
"""Append one tool-grading row to <DEV_BOT_ROOT>/.agents/logs/tools-grades.csv.

The CSV is install-level, not per-project: every project's sessions land in the
same file, each row tagged with the project it came from, so tool quality
accumulates across the whole workspace instead of fragmenting per consumer.

The subagents a slice delegated to are graded in a second, long-format file —
one row per delegation, carrying the grade, the measured duration and the notes:
`<DEV_BOT_ROOT>/.agents/logs/agent-delegations.csv`. It is long rather than a
column on the matrix because one session may delegate to the same agent many
times, and a single cell can hold neither a duration nor a per-run grade.

The script owns both files so the calling agent only supplies judgement:

  * canonical column order — session_id, datetime, project, notes, actor, then
    every tool column, MCP columns (`mcp:`) before skill columns (`skill:`)
  * a session-scoped row id `<session-id>-NN`, NN starting at 01
  * column union — a tool used for the first time becomes a new column and
    every earlier row is backfilled with 0 ("not used")
  * RFC-4180 quoting for the free-text notes, embedded line breaks included,
    written atomically
  * the notes keep their line breaks, and every grade of 1-3 must name its
    graded subject there

Usage:
    record-grades.py --notes $'tool-a: why it scored 3\\n\\ntool-b: why it scored 2' \\
        [--mcp <server>=<grade>]... \\
        [--mcp-tool <tool>=<grade>]... \\
        [--skill <name>=<grade>]... \\
        [--agent <name>=<grade>[@<delegation-id>]]... \\
        [--devbot-root DIR] [--project-root DIR] \\
        [--actor NAME] [--session-id ID] [--now "YYYY-MM-DD HH:MM:SS"]
    record-grades.py --last-row   # print this session+actor's last row id (or "none")

`--mcp-tool` targets the self-owned `devbot-tools` server, one column per tool.
`--project-root` defaults to the current directory — run from the project root.
"""

from __future__ import annotations

import argparse
import csv
import fcntl
import os
import sys
import tempfile
from collections.abc import Mapping
from datetime import datetime
from pathlib import Path
from typing import NoReturn

# The duration reader lives in the shared library. Resolved by walking up for
# the `_shared` directory rather than a fixed depth, so a copied (non-symlinked)
# skill still finds it.
_SHARED_DIR = next(
    (parent / "_shared" for parent in Path(__file__).resolve().parents
     if (parent / "_shared" / "delegations.py").is_file()),
    None,
)
if _SHARED_DIR is None:
    raise SystemExit("FATAL: cannot locate src/_shared beside this script")
if str(_SHARED_DIR) not in sys.path:
    sys.path.insert(0, str(_SHARED_DIR))
import delegations  # noqa: E402
import tool_grades  # noqa: E402

BASE_COLUMNS = ["session_id", "datetime", "project", "notes", "actor"]
DEV_TOOLS = "devbot-tools"
SESSION_ID_ENV = "DEV_BOT_SESSION_ID"
AGENT_NAME_ENV = "DEV_BOT_AGENT_NAME"
ROOT_ENV_VAR = "DEV_BOT_ROOT"
UNKNOWN_SESSION = "unknown"
UNKNOWN_ACTOR = "unknown"
# Rows written before the actor column existed all came from the primary agent,
# so a blank actor is backfilled with that rather than left to read as unknown.
DEFAULT_ACTOR = "devbot"
CSV_PARTS = (".agents", "logs", "tools-grades.csv")
# One row per delegation: the same agent is delegated to many times in a
# session, so this is long-format and has no row id.
AGENT_CSV_PARTS = (".agents", "logs", "agent-delegations.csv")
AGENT_COLUMNS = [
    "session_id",
    "datetime",
    "project",
    "delegating_actor",
    "agent",
    "delegation_id",
    "started",
    "duration_s",
    "grade",
    "notes",
]
# A directory holding this marker is a devbot install root. Used only for the
# walk-up fallback, when DEV_BOT_ROOT was not exported into the agent's shell.
ROOT_MARKER = ("src", "agentic")
MCP_PREFIX = "mcp:"
SKILL_PREFIX = "skill:"
GRADE_MIN, GRADE_MAX = 0, 5
# 1-3 mean "used, but something was wrong with it" — that something is what
# drives the keep/remove/substitute decision, so it must be written down.
GRADES_NEEDING_EXPLANATION = (1, 2, 3)
DATETIME_FORMAT = "%Y-%m-%d %H:%M:%S"
TMP_PREFIX = ".tools-grades-"
LOCK_SUFFIX = ".lock"


def _fail(prefix: str, message: str, code: int) -> NoReturn:
    print(f"{prefix}: {message}", file=sys.stderr)
    raise SystemExit(code)


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="record-grades.py",
        description="Append one tool-grading row to the shared tools-grades.csv.",
    )
    parser.add_argument("--notes", default="", help="free-text notes for this row (line breaks kept)")
    parser.add_argument("--mcp", action="append", default=[], metavar="NAME=GRADE",
                        help="grade an MCP server (repeatable)")
    parser.add_argument("--mcp-tool", action="append", default=[], metavar="TOOL=GRADE",
                        help=f"grade one {DEV_TOOLS} tool (repeatable)")
    parser.add_argument("--skill", action="append", default=[], metavar="NAME=GRADE",
                        help="grade a skill (repeatable)")
    parser.add_argument("--agent", action="append", default=[], metavar="NAME=GRADE",
                        help="grade a subagent this slice delegated to (repeatable)")
    parser.add_argument("--devbot-root", default=None,
                        help=f"devbot install root (default: ${ROOT_ENV_VAR}, else discover it)")
    parser.add_argument("--project-root", default=None,
                        help="project the session belongs to (default: the current directory)")
    parser.add_argument("--session-id", default=None, help="override the harness session id")
    parser.add_argument(
        "--actor", default=None, help=f"agent owning this row (default: ${AGENT_NAME_ENV})"
    )
    parser.add_argument("--now", default=None, help="row timestamp (default: now, local)")
    parser.add_argument(
        "--last-row",
        action="store_true",
        help="print the last row id for this session and actor, then exit (no row is written)",
    )
    parser.add_argument(
        "--verbose",
        action="store_true",
        help="kept for compatibility; a successful run already prints its row",
    )
    parser.add_argument(
        "--silent",
        action="store_true",
        help="print nothing on success (a row is still written)",
    )
    return parser.parse_args(argv)


def _parse_grade(flag: str, pair: str) -> tuple[str, int]:
    name, sep, raw = pair.rpartition("=")
    if not sep or not name.strip() or not raw.strip():
        _fail("ERROR", f"{flag} expects NAME=GRADE, got {pair!r}", 2)
    try:
        grade = int(raw.strip())
    except ValueError:
        _fail("ERROR", f"{flag} grade must be an integer 0-5, got {raw.strip()!r}", 2)
    if not (GRADE_MIN <= grade <= GRADE_MAX):
        _fail("ERROR", f"{flag} grade {grade} is out of range 0-5", 2)
    return name.strip(), grade


def _put(tools: dict[str, int], column: str, grade: int, flag: str) -> None:
    if column in tools:
        _fail("ERROR", f"{flag} {column!r} was given more than once", 2)
    tools[column] = grade


def collect_tools(args: argparse.Namespace) -> dict[str, int]:
    tools: dict[str, int] = {}
    for pair in args.mcp:
        name, grade = _parse_grade("--mcp", pair)
        if name == DEV_TOOLS:
            _fail("ERROR", f"--mcp {DEV_TOOLS} is graded per tool; use --mcp-tool", 2)
        _put(tools, MCP_PREFIX + name, grade, "--mcp")
    for pair in args.mcp_tool:
        name, grade = _parse_grade("--mcp-tool", pair)
        _put(tools, f"{MCP_PREFIX}{DEV_TOOLS}:{name}", grade, "--mcp-tool")
    for pair in args.skill:
        name, grade = _parse_grade("--skill", pair)
        _put(tools, SKILL_PREFIX + name, grade, "--skill")
    return tools


def _parse_agent(pair: str) -> tuple[str, int, str]:
    """`NAME=GRADE` or `NAME=GRADE@DELEGATION_ID`.

    The id is optional and, when given, is the only thing that decides which run
    the grade describes: two concurrent delegations of one agent cannot be told
    apart positionally once the reports come back in completion order.
    """
    spec, _, wanted = pair.rpartition("@")
    if not spec:
        spec, wanted = pair, ""
    raw, grade = _parse_grade("--agent", spec)
    return raw, grade, wanted.strip()


def collect_agents(args: argparse.Namespace, actor: str) -> list[tuple[str, int, str]]:
    """The subagents graded in this slice, in the order they were given.

    Order carries meaning only for an occurrence with no explicit id: it is
    paired with the oldest ungraded delegation of that agent, so grading the
    same agent twice attaches the two durations to the two rows.
    """
    graded: list[tuple[str, int, str]] = []
    mine = delegations.normalise_agent(actor)
    for pair in args.agent:
        raw, grade, wanted = _parse_agent(pair)
        name = delegations.normalise_agent(raw)
        if not name:
            _fail("ERROR", f"--agent expects NAME=GRADE, got {pair!r}", 2)
        if name == mine:
            _fail(
                "ERROR",
                f"--agent {name}={grade} is a self-grade: this row is written by {actor!r},"
                " and a subagent grading its own work is the one opinion the record excludes",
                2,
            )
        if grade == 0:
            _fail(
                "ERROR",
                f"--agent {name}=0 records nothing: 0 means 'not delegated to', and the row would"
                " consume a delegation that a real grade still needs",
                2,
            )
        if not delegations.first_party(name):
            allowed = ", ".join(sorted(delegations.FIRST_PARTY))
            _fail(
                "ERROR",
                f"--agent {name!r} is not a first-party subagent; grade one of: {allowed}",
                2,
            )
        graded.append((name, grade, wanted))
    return graded


def assert_delegations_exist(
    graded: list[tuple[str, int, str]],
    available: list[dict[str, object]],
    already: dict[str, dict[str, int | None]] | None = None,
) -> list[tuple[str, int, str]]:
    """Validate explicit delegation ids and return the ones still to record.

    Checked before either file is touched. An id already recorded **with the
    same grade** is an idempotent retry, not a conflict: the run that first
    wrote it may have died before publishing the matrix row, and refusing
    forever would make that state unrecoverable. A different grade for the same
    run is a real conflict and is refused.
    """
    known = {(str(entry["agent"]), str(entry.get("id") or "")) for entry in available}
    recorded = already or {}
    seen: set[tuple[str, str]] = set()
    pending: list[tuple[str, int, str]] = []
    for name, grade, wanted in graded:
        if not wanted:
            pending.append((name, grade, wanted))
            continue
        key = (name, wanted)
        if key in seen:
            _fail(
                "ERROR",
                f"--agent {name}={grade}@{wanted}: that delegation is graded twice"
                " in this run",
                2,
            )
        seen.add(key)
        if key not in known:
            _fail(
                "ERROR",
                f"--agent {name}={grade}@{wanted}: no {name} delegation with that id"
                " in this session",
                2,
            )
        previous = recorded.get(name, {}).get(wanted)
        if previous is not None:
            if previous == grade:
                continue
            _fail(
                "ERROR",
                f"--agent {name}={grade}@{wanted}: that delegation is already recorded"
                f" as {previous}",
                2,
            )
        pending.append((name, grade, wanted))
    return pending


def explanation_key(column: str) -> str:
    """The name the notes must mention for a graded tool.

    The last colon-separated segment, so `mcp:devbot-tools:format-md` only
    requires `format-md` and `skill:devbot:makefile` only `makefile`.
    """
    return column.rpartition(":")[2]


def assert_grades_explained(
    entries: list[tuple[str, int]], notes: str, subject: str = "tool"
) -> None:
    """Reject a 1-3 whose subject the notes never name.

    The mention test is the stats reader's own (`tool_grades.mentions`), so a row
    this accepts is one the report can attribute the reason to — a substring
    test accepted `po` because the notes said "support". Entries are taken as a
    list, one per graded occurrence: a dict would collapse `reviewer=2` and
    `reviewer=5` into the last, letting the low grade skip its explanation.
    """
    lines = [line for line in notes.split("\n") if line.strip()]
    unexplained = sorted({
        column
        for column, grade in entries
        if grade in GRADES_NEEDING_EXPLANATION
        and not any(tool_grades.mentions(line, column) for line in lines)
    })
    if unexplained:
        grades = "/".join(str(grade) for grade in GRADES_NEEDING_EXPLANATION)
        detail = ", ".join(
            f"{column} (mention {explanation_key(column)!r})" for column in unexplained
        )
        _fail(
            "ERROR",
            f"a grade of {grades} must be explained in --notes, naming the {subject}: {detail}",
            2,
        )


def normalise_notes(raw: str) -> str:
    """Keep the author's line breaks; drop only incidental whitespace.

    Line breaks are the point — a row whose notes run to a single long line is
    unreadable once the CSV is opened. So CRLF/CR become LF and each line's
    trailing whitespace is stripped, but the breaks themselves survive, along
    with a blank line between tool blocks.
    """
    lines = [line.rstrip() for line in raw.replace("\r\n", "\n").replace("\r", "\n").split("\n")]
    while lines and not lines[0]:
        lines.pop(0)
    while lines and not lines[-1]:
        lines.pop()
    return "\n".join(lines)


def project_name(project_root: str) -> str:
    """`<parent folder>/<folder>` for the project a session belongs to.

    From /home/me/Get-e/positioning-activities that is
    `Get-e/positioning-activities`: enough to tell sibling checkouts apart
    without carrying an absolute path into the CSV. A root with a single
    component yields just that component.
    """
    parts = [part for part in Path(project_root).parts if part not in (os.sep, "")]
    return "/".join(parts[-2:])


def resolve_devbot_root(
    explicit: str | None, environ: Mapping[str, str], script_path: Path
) -> str:
    """Locate the devbot install root that owns the shared CSV.

    Precedence: an explicit override, then $DEV_BOT_ROOT, then a walk up from
    this script's *real* location. Resolving the location matters because a
    project reaches the skill through a symlink
    (`.agents/skills/devbot/<area>/<skill>` -> `<root>/src/agentic/<area>/skills`,
    the link named after the skill's frontmatter name), so the unresolved path
    would point back into the project.
    """
    if explicit:
        return explicit
    env = (environ.get(ROOT_ENV_VAR) or "").strip()
    if env:
        return env
    for candidate in Path(script_path).resolve().parents:
        if candidate.joinpath(*ROOT_MARKER).is_dir():
            return str(candidate)
    marker = "/".join(ROOT_MARKER)
    _fail(
        "FATAL",
        f"cannot locate the devbot install root: ${ROOT_ENV_VAR} is unset and no ancestor of "
        f"{script_path} contains {marker}/",
        3,
    )


def resolve_session_id(explicit: str | None) -> str:
    if explicit:
        return explicit
    env = os.environ.get(SESSION_ID_ENV, "").strip()
    if env:
        return env
    print(
        f"WARN: {SESSION_ID_ENV} is not set — grouping this row under {UNKNOWN_SESSION!r}",
        file=sys.stderr,
    )
    return UNKNOWN_SESSION


def resolve_actor(explicit: str | None) -> str:
    """The agent that owns this row.

    A blank value never reaches the CSV, unlike the session id: a blank actor
    reads as "written before the column existed" and would be backfilled later,
    mislabelling the row.
    """
    candidate = (explicit or "").strip()
    if candidate:
        return candidate
    env = os.environ.get(AGENT_NAME_ENV, "").strip()
    if env:
        return env
    print(
        f"WARN: {AGENT_NAME_ENV} is not set — recording this row under {UNKNOWN_ACTOR!r}",
        file=sys.stderr,
    )
    return UNKNOWN_ACTOR


def read_existing(path: str) -> tuple[list[str], list[dict[str, object]]]:
    if not os.path.isfile(path):
        return [], []
    with open(path, newline="", encoding="utf-8") as fh:
        raw = [row for row in csv.reader(fh) if row]
    if not raw:
        return [], []
    header = raw[0]
    rows: list[dict[str, object]] = []
    for values in raw[1:]:
        rows.append({header[i]: (values[i] if i < len(values) else "") for i in range(len(header))})
    return header, rows


def next_row_id(rows: list[dict[str, object]], session: str) -> str:
    prefix = session + "-"
    highest = 0
    for row in rows:
        value = str(row.get("session_id") or "").strip()
        if value.startswith(prefix):
            suffix = value[len(prefix):]
            if suffix.isdigit():
                highest = max(highest, int(suffix))
    return f"{session}-{highest + 1:02d}"


def find_last_row(
    rows: list[dict[str, object]], session: str, actor: str
) -> dict[str, object] | None:
    """The highest-numbered row written by this session and actor, or ``None``.

    Actor matching is case-insensitive, and a row written before the actor
    column existed is attributed to the primary agent, matching the backfill
    rule above. Missing rows are not an error: the caller's slice is then the
    whole session.
    """
    prefix = session + "-"
    wanted_actor = (actor or "").strip().lower() or DEFAULT_ACTOR.lower()
    best: tuple[int, dict[str, object]] | None = None
    for row in rows:
        value = str(row.get("session_id") or "").strip()
        if not value.startswith(prefix):
            continue
        suffix = value[len(prefix):]
        if not suffix.isdigit():
            continue
        if "actor" not in row:
            row_actor = DEFAULT_ACTOR.lower()
        else:
            # A blank cell on a matrix that has the actor column means "not
            # known", not the legacy CamelCase default.
            row_actor = str(row.get("actor") or "").strip().lower()
        if row_actor != wanted_actor:
            continue
        number = int(suffix)
        if best is None or number > best[0]:
            best = (number, row)
    return best[1] if best is not None else None


def tool_sort_key(column: str) -> tuple[int, str]:
    return (0 if column.startswith(MCP_PREFIX) else 1, column)


def canonical_columns(tool_columns: list[str]) -> list[str]:
    return BASE_COLUMNS + sorted(tool_columns, key=tool_sort_key)


def target_mode(path: str) -> int:
    # mkstemp creates the temp file 0600; restore an existing file's mode, or
    # the umask default for a new one, so the CSV is never left owner-only.
    if os.path.exists(path):
        return os.stat(path).st_mode & 0o7777
    umask = os.umask(0)
    os.umask(umask)
    return 0o644 & ~umask


def stage_csv(
    path: str,
    columns: list[str],
    rows: list[dict[str, object]],
    tmp_prefix: str = TMP_PREFIX,
) -> str:
    """Write the whole CSV to a sibling temp file and return its path.

    Publishing is the caller's: the delegation record and the matrix are two
    files, so each is written in full first and only then renamed into place.
    That keeps a failed write from leaving either half-written.
    """
    dirpath = os.path.dirname(path) or "."
    os.makedirs(dirpath, exist_ok=True)
    tool_columns = set(columns) - set(BASE_COLUMNS)
    fd, tmp = tempfile.mkstemp(dir=dirpath, prefix=tmp_prefix, suffix=".tmp")
    try:
        with os.fdopen(fd, "w", newline="", encoding="utf-8") as fh:
            writer = csv.writer(fh, lineterminator="\n")
            writer.writerow(columns)
            for row in rows:
                values: list[object] = []
                for column in columns:
                    if column in tool_columns:
                        values.append(row.get(column, 0))
                    else:
                        values.append(row.get(column, ""))
                writer.writerow(values)
        os.chmod(tmp, target_mode(path))
        return tmp
    except OSError as exc:
        if os.path.exists(tmp):
            os.unlink(tmp)
        _fail("FATAL", f"cannot write {path}: {exc}", 3)


def write_csv(
    path: str,
    columns: list[str],
    rows: list[dict[str, object]],
    tmp_prefix: str = TMP_PREFIX,
) -> None:
    tmp = stage_csv(path, columns, rows, tmp_prefix)
    try:
        os.replace(tmp, path)
    except OSError as exc:
        if os.path.exists(tmp):
            os.unlink(tmp)
        _fail("FATAL", f"cannot write {path}: {exc}", 3)


def agent_csv_path(root: str) -> str:
    return os.path.join(root, *AGENT_CSV_PARTS)


def consumed_delegations(
    rows: list[dict[str, object]], session: str
) -> dict[str, dict[str, int | None]]:
    """Delegations of this session already graded, keyed by agent then id.

    A delegation is identified by the harness's own id for it — unique by
    construction. The start second is not good enough: two children of the same
    agent can start inside one second, and the second grade would then find its
    delegation already consumed.
    """
    used: dict[str, dict[str, int | None]] = {}
    for row in rows:
        if str(row.get("session_id") or "") != session:
            continue
        delegation_id = str(row.get("delegation_id") or "").strip()
        if not delegation_id:
            continue
        try:
            grade: int | None = int(str(row.get("grade") or "").strip())
        except ValueError:
            grade = None
        agent = str(row.get("agent") or "")
        used.setdefault(agent, {})[delegation_id] = grade
    return used


def pair_delegations(
    graded: list[tuple[str, int, str]],
    available: list[dict[str, object]],
    consumed: dict[str, dict[str, int | None]],
) -> list[dict[str, object]]:
    """Attach each --agent occurrence to the delegation it describes.

    An explicit `@id` is resolved by id, which is the only sound way to grade a
    run when the same agent ran more than once. Without one, pairing is
    positional and oldest-first: a delegation already recorded is skipped, never
    re-used, and an occurrence with nothing left to pair keeps its grade and
    records no duration.
    """
    queues: dict[str, list[dict[str, object]]] = {}
    for entry in available:
        queues.setdefault(str(entry["agent"]), []).append(entry)
    pairs: list[dict[str, object]] = []
    taken: set[str] = set()
    for name, grade, wanted in graded:
        picked: dict[str, object] | None = None
        if wanted:
            if wanted in consumed.get(name, {}) or wanted in taken:
                _fail(
                    "ERROR",
                    f"--agent {name}={grade}@{wanted}: that delegation is already recorded",
                    2,
                )
            for candidate in queues.get(name, []):
                if str(candidate.get("id") or "") == wanted:
                    picked = candidate
                    break
        else:
            for candidate in queues.get(name, []):
                delegation_id = str(candidate.get("id") or "").strip()
                if delegation_id and delegation_id in consumed.get(name, {}):
                    continue
                picked = candidate
                break
        if picked is not None:
            queues[name].remove(picked)
            taken.add(str(picked.get("id") or ""))
        pairs.append({"agent": name, "grade": grade, "delegation": picked})
    return pairs


def agent_rows(
    session: str,
    project: str,
    now: str,
    actor: str,
    pairs: list[dict[str, object]],
    notes: str,
) -> list[dict[str, object]]:
    rows: list[dict[str, object]] = []
    for pair in pairs:
        delegation = pair["delegation"] or {}
        rows.append({
            "session_id": session,
            "datetime": now,
            "project": project,
            "delegating_actor": actor,
            "agent": pair["agent"],
            "delegation_id": str(delegation.get("id") or ""),
            "started": str(delegation.get("started") or ""),
            "duration_s": delegation.get("duration_s"),
            "grade": pair["grade"],
            "notes": notes,
        })
    return rows


def assert_agent_header(header: list[str], path: str) -> None:
    """Refuse a foreign delegation record before anything is written.

    The tools row goes first, so a header this run cannot append to would
    otherwise leave a matrix row with no delegation record beside it.
    """
    if header and header != AGENT_COLUMNS:
        _fail("FATAL", f"{path} has an unexpected header: {header}", 3)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    root = resolve_devbot_root(args.devbot_root, os.environ, Path(__file__))
    csv_path = os.path.join(root, *CSV_PARTS)
    session = resolve_session_id(args.session_id)
    actor = resolve_actor(args.actor)

    if args.last_row:
        _, rows = read_existing(csv_path)
        last = find_last_row(rows, session, actor)
        print(str(last["session_id"]) if last else "none")
        return 0

    tools = collect_tools(args)
    graded_agents = collect_agents(args, actor)
    notes = normalise_notes(args.notes)
    assert_grades_explained(list(tools.items()), notes)
    if graded_agents:
        assert_grades_explained(
            [(f"agent:{name}", grade) for name, grade, _ in graded_agents],
            notes,
            subject="subagent",
        )

    os.makedirs(os.path.dirname(csv_path) or ".", exist_ok=True)
    project = project_name(args.project_root or os.getcwd())
    now = args.now or datetime.now().strftime(DATETIME_FORMAT)

    # Everything that can fail deterministically is resolved before the tools
    # row is written: a record this run cannot append to must not leave a matrix
    # row beside it that looks finished.
    agent_path = agent_csv_path(root) if graded_agents else ""
    delegated: list[dict[str, object]] = []
    if graded_agents:
        project_root = args.project_root or os.getcwd()
        if not delegations.resolve_harness(os.environ, project_root):
            named = delegations.configured_harness(os.environ, project_root)
            if named:
                supported = ", ".join(delegations.READABLE_HARNESSES)
                reason = (
                    f"the configured harness {named!r} is one this reader has no"
                    f" backend for (it reads: {supported})"
                )
            else:
                reason = (
                    "DEV_BOT_HARNESS is unset and no project or global config answers"
                )
            print(
                f"WARN: cannot read delegation durations — {reason};"
                " the grades are still recorded",
                file=sys.stderr,
            )
        delegated = delegations.for_session(
            session, environ=os.environ, project_root=project_root
        )

    # Exclusive lock around the whole read-modify-write: write_csv is atomic
    # per write, but two concurrent appends would otherwise read the same base
    # and the later os.replace would silently drop the earlier row. With the
    # CSV shared across projects this serialises unrelated sessions too, which
    # is exactly why the lock is keyed off the CSV path rather than a project.
    delegation_rows: list[dict[str, object]] = []
    with open(csv_path + LOCK_SUFFIX, "w", encoding="utf-8") as lock_fh:
        fcntl.flock(lock_fh, fcntl.LOCK_EX)
        try:
            header, rows = read_existing(csv_path)
            tool_columns = [column for column in header if column not in BASE_COLUMNS]
            for column, grade in tools.items():
                if grade >= 1 and column not in tool_columns:
                    tool_columns.append(column)

            # The delegation record is validated, staged and published first,
            # and the matrix row last. Both are written in full before either
            # rename, so a failed write leaves neither file half-updated — and a
            # rejection never leaves a matrix row behind with nothing beside it.
            agent_existing: list[dict[str, object]] = []
            if agent_path:
                agent_header, agent_existing = read_existing(agent_path)
                assert_agent_header(agent_header, agent_path)
                consumed = consumed_delegations(agent_existing, session)
                pending = assert_delegations_exist(graded_agents, delegated, consumed)
                pairs = pair_delegations(pending, delegated, consumed)
                delegation_rows = agent_rows(session, project, now, actor, pairs, notes)
                if delegation_rows:
                    agent_tmp = stage_csv(
                        agent_path,
                        AGENT_COLUMNS,
                        agent_existing + delegation_rows,
                        tmp_prefix=".agent-delegations-",
                    )
                    os.replace(agent_tmp, agent_path)

            # A matrix with no `actor` column predates it, so every row it holds
            # came from the primary agent and is stamped accordingly. This is a
            # one-time migration keyed on the header, not a rule about empty
            # cells: once the column exists, a blank actor means "not known" and
            # is left alone.
            if "actor" not in header:
                for row in rows:
                    row["actor"] = DEFAULT_ACTOR

            new_row: dict[str, object] = {
                "session_id": next_row_id(rows, session),
                "datetime": now,
                "project": project,
                "notes": notes,
                "actor": actor,
            }
            for column in tool_columns:
                new_row[column] = tools.get(column, 0)
            rows.append(new_row)

            write_csv(csv_path, canonical_columns(tool_columns), rows)
        finally:
            fcntl.flock(lock_fh, fcntl.LOCK_UN)

    if not args.silent:
        graded = ", ".join(
            f"{column}={grade}" for column, grade in sorted(tools.items()) if grade
        )
        zeros = sum(1 for grade in tools.values() if not grade)
        print(f"recorded {new_row['session_id']} -> {csv_path}")
        print(f"  project: {project} | actor: {actor} | {now}")
        print(f"  graded: {graded or '(nothing above 0)'}"
              + (f" | {zeros} column(s) at 0" if zeros else ""))
        if delegation_rows:
            print(f"recorded {len(delegation_rows)} delegation(s) -> {agent_path}")
            for row in delegation_rows:
                duration = row["duration_s"]
                shown = "duration unknown" if duration is None else f"{duration}s"
                started = row["started"] or "delegation not found"
                label = f"{row['agent']}={row['grade']}"
                if row["delegation_id"]:
                    label += f"@{row['delegation_id']}"
                print(f"  {label} | {shown} | {started}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
