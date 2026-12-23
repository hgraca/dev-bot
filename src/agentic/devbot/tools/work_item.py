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
import contextlib
import datetime
import fcntl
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

ROOT_STAMP = r"\d{8}-\d{6}"
# the naming create writes; older roots predate the NN counter and stay promotable
ROOT_PATTERN = rf"{ROOT_STAMP}-\d{{2}}-"
ROOT_NAME = re.compile(rf"^{ROOT_STAMP}-[a-z0-9]")
SLUG = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")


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
        report = json.loads(result.stdout)
    except ValueError:
        raise SystemExit("FATAL: project-for-path did not return JSON")
    if not isinstance(report, dict) or not report.get("path"):
        raise SystemExit("FATAL: project-for-path returned no project path")
    return report


def plain_relative(value: str) -> bool:
    if os.path.isabs(value) or value.startswith("~"):
        return False
    return ".." not in value.replace("\\", "/").split("/")


def work_dir(project: str | None) -> pathlib.Path:
    """The owning project's memory/work directory."""
    resolved = resolve(project if project is not None else ".")
    if project is None and resolved.get("type") == "polyrepo":
        raise SystemExit(
            "ERROR: a polyrepo session has no single project — pass --project <path|name>"
        )
    devbot_dir = (resolved.get("config") or {}).get("devbot_dir") or ".agents"
    if not plain_relative(str(devbot_dir)):
        raise SystemExit(f"FATAL: devbot_dir {devbot_dir!r} escapes the project")
    root = pathlib.Path(resolved["path"])
    walked = root
    for part in (*pathlib.PurePosixPath(str(devbot_dir)).parts, "memory", "work"):
        walked = walked / part
        if walked.is_symlink():
            raise SystemExit(f"FATAL: {walked} is a symlink — refusing to write through it")
    work = root / str(devbot_dir) / "memory" / "work"
    try:
        work.resolve().relative_to(root.resolve())
    except ValueError:
        raise SystemExit(f"FATAL: {work} resolves outside the project {root}")
    return work


def safe_path(work: pathlib.Path, *parts: str) -> pathlib.Path:
    """A path under work/ refused when any component of it is a symlink."""
    walked = work
    for part in parts:
        walked = walked / part
        if walked.is_symlink():
            raise SystemExit(f"FATAL: {walked} is a symlink — refusing to use it")
    return walked


@contextlib.contextmanager
def create_lock(todo: pathlib.Path):
    """Serialise the reuse scan and allocation of a new root."""
    todo.mkdir(parents=True, exist_ok=True)
    with open(todo / ".create.lock", "w", encoding="utf-8") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(handle, fcntl.LOCK_UN)


def roots(state: pathlib.Path):
    """The work-item roots directly under one state directory."""
    if not state.is_dir():
        return []
    return sorted(
        p
        for p in state.iterdir()
        if p.is_dir() and not p.is_symlink() and re.match(ROOT_PATTERN, p.name)
    )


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
    if not SLUG.match(slug):
        return fail(f"a slug is lowercase letters, digits and single dashes: {slug!r}", EXIT_USAGE)

    todo = safe_path(work, "todo")
    name_pattern = re.compile(rf"^{ROOT_STAMP}-(?:\d{{2}}-)?{re.escape(slug)}$")
    with create_lock(todo):
        for state in ("active", "todo"):
            state_dir = safe_path(work, state)
            if not state_dir.is_dir():
                continue
            for root in sorted(p for p in state_dir.iterdir() if p.is_dir()):
                if root.is_symlink():
                    raise SystemExit(f"FATAL: {root} is a symlink — refusing to reuse it")
                if name_pattern.match(root.name):
                    print(root)
                    return EXIT_OK

        stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d-%H%M%S")
        taken = {r.name[: len(stamp) + 3] for r in roots(todo)}
        number = next(n for n in range(1, 100) if f"{stamp}-{n:02d}" not in taken)
        root = todo / f"{stamp}-{number:02d}-{slug}"
        try:
            root.mkdir()
            (root / "backlog.md").write_text(
                backlog_text(args.title, args.brief), encoding="utf-8"
            )
        except OSError as error:
            return fail(f"could not write {root}: {error}")
    print(root)
    return EXIT_OK


def move_root(root: pathlib.Path, dest: pathlib.Path) -> str | None:
    """Move a root into its new state, refusing to nest it in an existing one."""
    if dest.exists():
        return f"{dest} already exists — refusing to nest {root.name} inside it"
    try:
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(root), str(dest))
    except OSError as error:
        return f"could not move {root} to {dest}: {error}"
    return None


def probe_symlinks(base: pathlib.Path, parts) -> None:
    walked = base
    for part in parts:
        walked = walked / part
        if walked.is_symlink():
            raise SystemExit(f"FATAL: {walked} is a symlink — refusing to use it")


def locate_root(work: pathlib.Path, target: str):
    """Find a work-item root by name or path across todo/ and active/.

    Returns (state, root, is_nested): `root` is the top-level folder under
    `work/<state>/`, and `is_nested` is true when the caller named a folder
    inside it — a story root that belongs to its epic.
    """
    for state in ("todo", "active"):
        state_dir = safe_path(work, state)
        if "/" not in target and ROOT_NAME.match(target) and (state_dir / target).is_dir():
            probe_symlinks(state_dir, [target])
            return state, state_dir / target, False

    given = pathlib.Path(target)
    probes: list[tuple[pathlib.Path, tuple[str, ...]]] = []
    if given.is_absolute():
        probes.append((pathlib.Path(given.anchor), given.parts[1:]))
    else:
        probes.append((pathlib.Path.cwd(), given.parts))
        probes.extend(
            (safe_path(work, state), given.parts) for state in ("todo", "active")
        )
    candidate = None
    for base, parts in probes:
        walked = base
        present = True
        for part in parts:
            walked = walked / part
            if walked.is_symlink():
                raise SystemExit(f"FATAL: {walked} is a symlink — refusing to use it")
            if not walked.exists():
                present = False
                break
        if present:
            candidate = walked.resolve()
            break
    if candidate is None:
        return None, None, False

    for state in ("todo", "active"):
        state_dir = safe_path(work, state).resolve()
        if state_dir in candidate.parents:
            rel = candidate.relative_to(state_dir)
            top = rel.parts[0]
            if not ROOT_NAME.match(top):
                return None, None, False
            probe_symlinks(state_dir, [top])
            return state, state_dir / top, len(rel.parts) > 1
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

    dest = safe_path(work, "active", root.name)
    failure = move_root(root, dest)
    if failure:
        return fail(failure)
    print(dest)
    return EXIT_OK


def git(repo: pathlib.Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", str(repo), *args], capture_output=True, text=True, timeout=120
    )


def worktree_tool() -> str:
    override = os.environ.get("WORKTREE_TOOL")
    if override:
        return override
    here = pathlib.Path(__file__).resolve()
    return str(here.parents[3] / "agentic" / "git" / "tools" / "worktree.sh")


def worktrees(repo: pathlib.Path) -> tuple[bool, dict[str, str]]:
    """{branch: path} for every linked worktree; ok is False when git cannot tell."""
    out = git(repo, "worktree", "list", "--porcelain")
    if out.returncode != 0:
        return False, {}
    found: dict[str, str] = {}
    blocks = [block for block in out.stdout.split("\n\n") if block.strip()]
    for block in blocks[1:]:  # the first block is the main checkout
        path, branch = None, None
        for line in block.splitlines():
            if line.startswith("worktree "):
                path = line[len("worktree ") :]
            elif line.startswith("branch refs/heads/"):
                branch = line[len("branch refs/heads/") :]
        if path and branch:
            found[branch] = path
    return True, found


def worktree_path(repo: pathlib.Path, branch: str) -> str | None:
    ok, found = worktrees(repo)
    return found.get(branch) if ok else None


def default_branch(repo: pathlib.Path) -> str | None:
    remote = subprocess.run(
        ["git", "-C", str(repo), "ls-remote", "--symref", "origin", "HEAD"],
        capture_output=True, text=True, timeout=60,
    )
    if remote.returncode == 0:
        for line in remote.stdout.splitlines():
            if line.startswith("ref: refs/heads/") and line.endswith("\tHEAD"):
                return line[len("ref: refs/heads/") : -len("\tHEAD")]
    out = git(repo, "symbolic-ref", "--short", "refs/remotes/origin/HEAD")
    if out.returncode == 0 and out.stdout.strip():
        return out.stdout.strip().removeprefix("origin/")
    for candidate in ("main", "master"):
        if git(repo, "rev-parse", "--verify", "-q", f"origin/{candidate}").returncode == 0:
            return candidate
    return None


def local_ref(repo: pathlib.Path, branch: str) -> bool:
    return git(repo, "rev-parse", "--verify", "-q", f"refs/heads/{branch}").returncode == 0


def branch_gate(repo: pathlib.Path, branch: str) -> str | None:
    """None when <branch> is landed, else the reason it is not."""
    current = git(repo, "rev-parse", "--abbrev-ref", "HEAD").stdout.strip()
    if current == branch:
        return f"{branch} is checked out in the main checkout"
    ok, found = worktrees(repo)
    if not ok:
        return f"cannot list worktrees for {branch}"
    wt = found.get(branch)
    if wt:
        status = git(pathlib.Path(wt), "status", "--porcelain")
        if status.returncode != 0:
            return f"cannot read the status of {branch}'s worktree {wt}"
        if status.stdout.strip():
            return f"{branch} has uncommitted changes in its worktree {wt}"

    default = default_branch(repo)
    if default is None:
        return f"cannot resolve origin/<default> for {branch}"
    if branch == default:
        return f"{branch} is the repository's default branch"
    pr = subprocess.run(
        [
            "gh", "pr", "list", "--head", branch, "--base", default, "--state", "all",
            "--json", "number,state,headRefOid,mergedAt",
        ],
        cwd=str(repo), capture_output=True, text=True, timeout=120,
    )
    if pr.returncode != 0:
        return f"cannot verify {branch} with gh: {pr.stderr.strip() or pr.stdout.strip()}"
    try:
        pulls = json.loads(pr.stdout)
    except ValueError:
        return f"gh did not return JSON for {branch}"

    if any(p.get("state") == "OPEN" for p in pulls):
        return f"{branch} has an open pull request"
    if any(p.get("state") != "MERGED" for p in pulls):
        return f"{branch} has a closed pull request that was not merged"
    merged = sorted(
        (p for p in pulls if p.get("state") == "MERGED"),
        key=lambda p: p.get("mergedAt") or "",
    )
    if merged:
        head = merged[-1].get("headRefOid", "")
        remote_ref = f"refs/remotes/origin/{branch}"
        if git(repo, "rev-parse", "--verify", "-q", remote_ref).returncode == 0:
            remote_tip = git(repo, "rev-parse", remote_ref).stdout.strip()
            if remote_tip != head:
                return f"origin/{branch} does not match the merged head"
        if not local_ref(repo, branch):
            return None  # the ref is already gone; its merged head is the evidence
        tip = git(repo, "rev-parse", f"refs/heads/{branch}")
        if tip.returncode != 0 or not tip.stdout.strip():
            return f"{branch} has no readable tip"
        if tip.stdout.strip() != head:
            ahead = git(repo, "rev-list", "--count", f"{head}..refs/heads/{branch}")
            if ahead.returncode == 0 and ahead.stdout.strip() != "0":
                return f"{branch} holds commits past its merged head"
            return f"{branch} does not hold its merged head"
        return None

    if not local_ref(repo, branch):
        return f"{branch} has no pull request and no local ref"
    remote_ref = f"refs/remotes/origin/{branch}"
    if git(repo, "rev-parse", "--verify", "-q", remote_ref).returncode != 0:
        return f"{branch} has no pull request and no origin/{branch} — not pushed"
    unpushed = git(repo, "rev-list", "--count", f"{remote_ref}..refs/heads/{branch}")
    remote_only = git(repo, "rev-list", "--count", f"refs/heads/{branch}..{remote_ref}")
    if unpushed.stdout.strip() != "0" or remote_only.stdout.strip() != "0":
        return f"{branch} and origin/{branch} differ — not landed"
    ancestor = git(
        repo, "merge-base", "--is-ancestor", f"refs/heads/{branch}", f"origin/{default}"
    )
    if ancestor.returncode != 0:
        return f"{branch} has no pull request and is not merged into origin/{default}"
    return None


def drop_branch(repo: pathlib.Path, branch: str) -> str | None:
    """Remove <branch>'s worktree and local ref. None on success, else the failure."""
    if worktree_path(repo, branch):
        tool = worktree_tool()
        removed = subprocess.run(
            ["bash", tool, "remove", branch, "--project", str(repo)],
            capture_output=True, text=True, timeout=600,
        )
        if removed.returncode != 0:
            return (
                f"worktree removal failed for {branch}: "
                f"{removed.stderr.strip() or removed.stdout.strip()}"
            )
    if not local_ref(repo, branch):
        return None  # nothing left to delete
    deleted = git(repo, "branch", "-D", "--", branch)
    if deleted.returncode != 0:
        return f"deleting {branch} failed: {deleted.stderr.strip() or deleted.stdout.strip()}"
    return None


def record_outcome(backlog: pathlib.Path, outcome: str, day: str) -> None:
    """Write a single **Delivery** line beside **Status** when there is none yet.

    A Delivery line already there is the session's own record — left as written.
    """
    text = backlog.read_text(encoding="utf-8") if backlog.exists() else ""
    lines = text.splitlines()
    if any(existing.startswith("**Delivery**:") for existing in lines):
        return
    line = f"**Delivery**: {outcome} {day}"
    for index, existing in enumerate(lines):
        if existing.startswith("**Status**:"):
            lines.insert(index + 1, line)
            break
    else:
        lines.append(line)
    backlog.write_text("\n".join(lines) + "\n", encoding="utf-8")


def cmd_archive(args) -> int:
    work = work_dir(args.project)
    state, root, nested = locate_root(work, args.root)
    if root is None:
        return fail(f"no work-item root named {args.root} under {work}/{{todo,active}}")
    if nested:
        return fail(f"{args.root} sits inside the epic root {root.name} — archive that root instead")
    if state != "active":
        return fail(f"{root.name} is not in active/ — promote it before archiving")

    repo = pathlib.Path(resolve(args.project if args.project is not None else ".")["path"])
    now = datetime.datetime.now(datetime.timezone.utc)
    dest = safe_path(
        work, "archive", now.strftime("%Y"), now.strftime("%m"), root.name
    )
    if dest.exists():
        return fail(
            f"refusing to archive {root.name}: {dest} already exists — nothing touched"
        )
    try:
        dest.parent.mkdir(parents=True, exist_ok=True)
    except OSError as error:
        return fail(f"refusing to archive {root.name}: cannot create {dest.parent}: {error}")
    for parent in (root.parent, dest.parent):
        if not parent.is_dir() or not os.access(parent, os.W_OK | os.X_OK):
            return fail(f"refusing to archive {root.name}: {parent} is not writable")
    backlog = root / "backlog.md"
    if backlog.is_symlink():
        return fail(f"refusing to archive {root.name}: {backlog} is a symlink")
    try:
        if backlog.exists():
            backlog.read_text(encoding="utf-8")
            writable = os.access(backlog, os.W_OK)
        else:
            writable = os.access(root, os.W_OK)
    except OSError as error:
        return fail(f"refusing to archive {root.name}: cannot read its record: {error}")
    if not writable:
        return fail(f"refusing to archive {root.name}: its record is not writable")

    if args.branch:
        fetched = subprocess.run(
            ["git", "-C", str(repo), "fetch", "--prune", "origin"],
            capture_output=True, text=True, timeout=300,
        )
        if fetched.returncode != 0:
            return fail(
                f"refusing to archive {root.name}: git fetch --prune origin failed: "
                f"{fetched.stderr.strip() or fetched.stdout.strip()}"
            )

    for branch in args.branch or []:
        reason = branch_gate(repo, branch)
        if reason:
            return fail(f"refusing to archive {root.name}: {reason}")

    dropped: list[str] = []
    for branch in args.branch or []:
        failure = drop_branch(repo, branch)
        if failure:
            already = f"; already dropped: {', '.join(dropped)}" if dropped else ""
            return fail(f"refusing to archive {root.name}: {failure}{already}")
        dropped.append(branch)

    failure = move_root(root, dest)
    if failure:
        return fail(failure)
    try:
        record_outcome(dest / "backlog.md", args.outcome, now.strftime("%Y-%m-%d"))
    except OSError as error:
        return fail(f"archived to {dest} but could not record the outcome: {error}")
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

    archive = sub.add_parser("archive", help="move a work-item root to work/archive/YYYY/MM/")
    archive.add_argument("--project", help="path or registered project name")
    archive.add_argument("--root", required=True, help="root folder name or path")
    archive.add_argument("--outcome", required=True, choices=["done", "abandoned"])
    archive.add_argument(
        "--branch", action="append", help="a branch the item owns (repeatable)"
    )
    archive.set_defaults(handler=cmd_archive)

    args = parser.parse_args(argv)
    return args.handler(args)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
