#!/usr/bin/env python3
"""work_item — one deterministic call per work-item lifecycle step.

The lifecycle lives in prose across several skills: create the root under
`memory/work/todo/`, promote it to `memory/work/active/`, archive it under
`memory/work/archive/YYYY/MM/`. Each step is a subcommand here, so a flow calls
the tool and prints the path it acted on instead of describing `mkdir`/`mv`.

Exit codes: 0 done, 1 refused or failed, 2 usage.

Usage:
    work_item.py create  --title <text> [--brief <text>] [--slug <slug>] [--project <path|name>]
    work_item.py promote --root <path|name> [--project <path|name>]
    work_item.py archive --root <path|name> --outcome done|abandoned
                         [--branch <name> …] [--project <path|name>]

`--project` is required in a polyrepo session only: omitted, the current project
is resolved from the working directory, and a polyrepo workspace is refused.
"""

from __future__ import annotations

import argparse
import datetime
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys

EXIT_OK = 0
EXIT_FAIL = 1
EXIT_USAGE = 2

ROOT_PATTERN = r"\d{8}-\d{6}-\d{2}-"


def fail(message: str, code: int = EXIT_FAIL) -> int:
    print(f"ERROR: {message}", file=sys.stderr)
    return code


def resolver_path() -> str:
    """Locate the project-for-path tool next to this script's tree."""
    override = os.environ.get("PROJECT_FOR_PATH")
    if override:
        return override
    here = pathlib.Path(__file__).resolve()
    return str(
        here.parents[3] / "tools" / "devbot-cli" / "tools" / "project-for-path.mcp.sh"
    )


def resolve(target: str) -> dict:
    resolver = resolver_path()
    if not os.path.exists(resolver):
        raise SystemExit(f"FATAL: project-for-path tool not found at {resolver}")
    try:
        result = subprocess.run(
            ["bash", resolver, target, "--json"],
            capture_output=True,
            text=True,
            timeout=60,
        )
    except subprocess.TimeoutExpired:
        raise SystemExit("FATAL: project-for-path timed out")
    if result.returncode != 0:
        raise SystemExit(
            f"FATAL: project-for-path failed ({result.returncode}): "
            f"{result.stderr.strip() or result.stdout.strip()}"
        )
    try:
        return json.loads(result.stdout)
    except ValueError:
        raise SystemExit("FATAL: project-for-path did not return JSON")


def work_dir(project: str | None) -> pathlib.Path:
    """The owning project's memory/work directory."""
    resolved = resolve(project if project is not None else ".")
    if project is None and resolved.get("type") == "polyrepo":
        raise SystemExit(
            "ERROR: a polyrepo session has no single project — pass --project <path|name>"
        )
    devbot_dir = (resolved.get("config") or {}).get("devbot_dir") or ".agents"
    return pathlib.Path(resolved["path"]) / devbot_dir / "memory" / "work"


def roots(state: pathlib.Path):
    """The work-item roots directly under one state directory."""
    if not state.is_dir():
        return []
    return sorted(p for p in state.iterdir() if p.is_dir() and re.match(ROOT_PATTERN, p.name))


def slugify(title: str) -> str:
    slug = re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")
    return slug[:50].rstrip("-")


def backlog_text(title: str, brief: str | None) -> str:
    lines = [
        "---",
        "tags: [work, plan]",
        f"description: {json.dumps(title)}",
        "---",
        "",
        f"# {title}",
        "",
        "**Status**: DRAFT",
    ]
    if brief:
        lines += ["", "## Brief", "", brief.strip()]
    return "\n".join(lines) + "\n"


def cmd_create(args) -> int:
    work = work_dir(args.project)
    slug = args.slug or slugify(args.title)
    if not slug:
        return fail("a title gives no slug — pass --slug", EXIT_USAGE)

    name_pattern = re.compile(rf"^{ROOT_PATTERN}{re.escape(slug)}$")
    for state in ("active", "todo"):
        for root in roots(work / state):
            if name_pattern.match(root.name):
                print(root)
                return EXIT_OK

    todo = work / "todo"
    todo.mkdir(parents=True, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    taken = {r.name[: len(stamp) + 3] for r in roots(todo)}
    number = next(n for n in range(1, 100) if f"{stamp}-{n:02d}" not in taken)
    root = todo / f"{stamp}-{number:02d}-{slug}"
    root.mkdir()
    (root / "backlog.md").write_text(backlog_text(args.title, args.brief), encoding="utf-8")
    print(root)
    return EXIT_OK


def locate_root(work: pathlib.Path, target: str):
    """Find a work-item root by name or path across todo/ and active/.

    Returns (state, root, is_nested): `root` is the top-level folder under
    `work/<state>/`, and `is_nested` is true when the caller named a folder
    inside it — a story root that belongs to its epic.
    """
    for state in ("todo", "active"):
        state_dir = work / state
        if "/" not in target and (state_dir / target).is_dir():
            return state, state_dir / target, False

    given = pathlib.Path(target)
    candidate = given if given.is_absolute() else pathlib.Path.cwd() / given
    candidate = candidate.resolve()
    for state in ("todo", "active"):
        state_dir = (work / state).resolve()
        if state_dir in candidate.parents:
            rel = candidate.relative_to(state_dir)
            return state, state_dir / rel.parts[0], len(rel.parts) > 1
    return None, None, False


def cmd_promote(args) -> int:
    work = work_dir(args.project)
    state, root, nested = locate_root(work, args.root)
    if root is None:
        return fail(f"no work-item root named {args.root} under {work}/{{todo,active}}")
    if nested:
        return fail(
            f"{args.root} sits inside the epic root {root.name} — promote that root instead: {root}"
        )
    if state == "active":
        print(root)
        return EXIT_OK

    dest = work / "active" / root.name
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(root), str(dest))
    print(dest)
    return EXIT_OK


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Work-item lifecycle steps")
    sub = parser.add_subparsers(dest="command", required=True)

    create = sub.add_parser("create", help="create a work-item root under work/todo/")
    create.add_argument("--project", help="path or registered project name")
    create.add_argument("--title", required=True, help="the work item's title")
    create.add_argument("--brief", help="the brief paragraph for backlog.md")
    create.add_argument("--slug", help="folder slug (default: derived from --title)")
    create.set_defaults(handler=cmd_create)

    promote = sub.add_parser("promote", help="move a work-item root to work/active/")
    promote.add_argument("--project", help="path or registered project name")
    promote.add_argument("--root", required=True, help="root folder name or path")
    promote.set_defaults(handler=cmd_promote)

    args = parser.parse_args(argv)
    return args.handler(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
