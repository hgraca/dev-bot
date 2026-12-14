#!/usr/bin/env python3
"""Report the memory notes a checkout holds unpublished, pending or landed.

A session writes its notes in the checkout and publishes them through a pull
request; `devbot:commit-memories` then selects only the files that capture wrote.
A session that dies before publishing leaves its notes dirty, and every later
publish walks past them. This tool classifies each dirty vault path by the
content the publish would carry — the working-tree file, or its absence — against
the refs that can already hold it:

  orphan   every ref was read and none holds it — unpublished, safe to publish
  pending  the tip of an open memories pull request holds it — nothing to do
  landed   origin/<default> holds it — pull to clear it
  unknown  a ref could not be read, so nothing is proven — report, never publish

The rule that shapes the code: an `orphan` is emitted only when every signal was
read. A missing base ref, an unreadable default branch, a failed `gh` listing or
a memories branch that cannot be fetched all yield `unknown`, because guessing
there would republish work another ref already holds.

A staged-but-uncommitted change alone is not classified: a publish copies the
working tree, so that content is not what would go out.

Usage:
    memory-residue.py                      # markdown, this checkout
    memory-residue.py --json               # orphans, pending, landed, unknown, degraded
    memory-residue.py --cwd ../other       # classify another checkout
    memory-residue.py --pr 289=chore/...   # name a pull request without gh

Exit: 0 with a report in every case but a bad argument (2) or a directory that is
not a git repository (1) — a sweeping tool never fails a finish flow over a gap
it can report. `gh` is optional: without it pull requests are not discovered, and
every candidate is reported `unknown` instead of published.

Known limits: a note inside a gitignored directory is invisible to `git status`
and could not be published anyway.

Dependencies: python3, git; gh for pull-request discovery (optional).
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

sys.path.insert(
    0,
    os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "..", "_shared"
    ),
)
try:
    import resolve_project  # noqa: E402
except ImportError:  # a partial install keeps only the tool script
    resolve_project = None  # type: ignore[assignment]

VAULT = ".agents/memory"
STORE = "storage/global-memories"

# The exact titles the memory publisher gives its standing pull requests.
MEMORY_TITLES = (
    "chore(agents): commit memories and lessons learned",
    "chore(global-memories): commit global memories and lessons learned",
)

# `gh pr list` caps a page at 100 and the flow reads one page.
PR_LIMIT = 200

# A ref comparison's outcome. `UNKNOWN` is not `NO`: it means the ref could not
# be read, which must never be read as "nothing holds it".
YES, NO, UNKNOWN = "yes", "no", "unknown"

# `worktree_blob`'s answer when git cannot read a file that exists.
READ_ERROR = "<unreadable>"


@dataclass(frozen=True)
class Entry:
    path: str
    state: str
    stream: str = "vault"


@dataclass(frozen=True)
class Pending:
    path: str
    pr: int
    stream: str = "vault"


@dataclass
class Residue:
    root: Path
    orphans: list[Entry] = field(default_factory=list)
    pending: list[Pending] = field(default_factory=list)
    landed: list[Entry] = field(default_factory=list)
    unknown: list[Entry] = field(default_factory=list)
    degraded: list[str] = field(default_factory=list)


def run(*args, cwd) -> str | None:
    """Git's stdout, or None when the command could not answer."""
    result = subprocess.run(
        ["git", "-C", str(cwd), *args], capture_output=True, text=True, check=False
    )
    return result.stdout if result.returncode == 0 else None


def gh(*args, cwd) -> tuple[str | None, str]:
    """`gh`'s stdout and an empty string, or None and why it could not answer."""
    if shutil.which("gh") is None:
        return None, "gh is not installed"
    try:
        result = subprocess.run(
            ["gh", *args], cwd=cwd, capture_output=True, text=True, check=False
        )
    except OSError as error:  # a spawn failure other than a missing binary
        return None, f"gh could not be run: {error}"
    if result.returncode != 0:
        return None, f"gh {args[0]} failed: {result.stderr.strip()}"
    return result.stdout, ""


def repo_root(cwd) -> Path:
    out = run("rev-parse", "--show-toplevel", cwd=cwd)
    if not out:
        raise SystemExit(f"FATAL: {cwd} is not inside a git repository")
    return Path(out.strip())


def has_origin(root: Path) -> bool:
    return bool(run("remote", "get-url", "origin", cwd=root))


def resolves(root: Path, ref: str) -> bool:
    return run("rev-parse", "--verify", "--quiet", ref, cwd=root) is not None


def fetch_ref(root: Path, branch: str) -> str:
    """Refresh `refs/remotes/origin/<branch>`; "" when it is usable, else why not.

    The ref is fetched even when it exists: an open pull request's tip moves, and
    a stale ref would report content the branch already holds as unpublished.
    """
    ref = f"refs/remotes/origin/{branch}"
    if not has_origin(root):
        # Nothing to refresh from: a local ref is the only truth there is.
        return "" if resolves(root, ref) or resolves(root, f"refs/heads/{branch}") else f"no origin remote and no ref for {branch}"
    depth = (
        ["--depth", "1"]
        if (run("is-shallow-repository", cwd=root) or "").strip() == "true"
        else []
    )
    fetched = run(
        "fetch", *depth, "origin", f"+refs/heads/{branch}:{ref}", cwd=root
    )
    if fetched is None:
        return f"cannot fetch the memories branch {branch}: its notes read as unknown"
    return ""


def remote_default_branch(root: Path) -> tuple[str | None, str]:
    """Ask the remote which branch its HEAD points at; "" in the reason on success.

    The local `origin/HEAD` symref is a cache: a repository that renamed its
    default branch keeps the old link, and comparing against the wrong ref turns
    merged notes into orphans.
    """
    out = run("ls-remote", "--symref", "origin", "HEAD", cwd=root)
    if out is None:
        return None, "cannot read the default branch from origin"
    for line in out.splitlines():
        fields = line.split()
        if len(fields) >= 2 and fields[0] == "ref:" and fields[1].startswith("refs/heads/"):
            return fields[1].removeprefix("refs/heads/"), ""
    return None, "origin HEAD names no branch"


def default_branch(root: Path) -> tuple[str | None, str]:
    """The default branch name from the remote, and why not when it is None.

    Only the remote can say which branch is the default: the cached
    `refs/remotes/origin/HEAD` survives a rename and would point at the old one,
    turning merged notes into orphans. It is read only when there is no origin to
    ask, where nothing can disagree with it.
    """
    if not has_origin(root):
        out = run("symbolic-ref", "--short", "refs/remotes/origin/HEAD", cwd=root)
        if out:
            name = out.strip().removeprefix("origin/")
            return name, "" if resolves(root, f"refs/remotes/origin/{name}") else "no origin remote: the default branch is unknown"
        return None, "no origin remote: the default branch is unknown"

    name, problem = remote_default_branch(root)
    if not name:
        stdout, gh_problem = gh(
            "repo",
            "view",
            "--json",
            "defaultBranchRef",
            "--jq",
            ".defaultBranchRef.name",
            cwd=root,
        )
        if stdout and stdout.strip():
            name = stdout.strip()
        else:
            show = run("remote", "show", "origin", cwd=root) or ""
            for line in show.splitlines():
                if line.strip().startswith("HEAD branch:"):
                    name = line.split(":", 1)[1].strip()
                    break
            problem = f"{problem}; {gh_problem}" if gh_problem else problem
    if not name:
        return None, f"cannot read the default branch from the remote ({problem})"
    gap = fetch_ref(root, name)
    return (name, "") if not gap else (None, gap)


def status_entries(root: Path, paths: list[str]) -> list[Entry] | None:
    """Every change under `paths`, or None when git could not read the index.

    An unreadable status is not a clean checkout: the caller must report it.
    """
    # No existence filter: a pathspec still reports deletions when the whole
    # vault directory is gone, and that removal is unpublished work too.
    out = run(
        "status",
        "--porcelain",
        "-z",
        "--untracked-files=all",
        "--",
        *paths,
        cwd=root,
    )
    if out is None:
        return None
    records = out.split("\0")
    entries: list[Entry] = []
    index = 0
    while index < len(records):
        record = records[index]
        index += 1
        if len(record) < 4:
            continue
        code, path = record[:2], record[3:]
        if code[0] in "RC":
            source = records[index] if index < len(records) else ""
            index += 1  # the source path is its own NUL field, never a record
            entries.append(Entry(path, "renamed" if code[0] == "R" else "copied"))
            if code[0] == "R" and source and source != path:
                entries.append(Entry(source, "deleted"))
        elif "U" in code or code in ("AA", "DD"):
            entries.append(Entry(path, "conflicted"))
        elif code == "??":
            entries.append(Entry(path, "untracked"))
        elif "D" in code:
            entries.append(Entry(path, "deleted"))
        else:
            entries.append(Entry(path, "modified"))
    return entries


def worktree_blob(root: Path, rel: str) -> str | None:
    """The content a publish copies, or None when the file is gone.

    `lexists` on purpose: a dangling symlink still occupies the path and git
    stores its target as the blob, so it is not a removal.
    """
    if not os.path.lexists(root / rel):
        return None
    if os.path.islink(root / rel):
        return READ_ERROR  # committing through a symlink is forbidden
    out = run("hash-object", "--", rel, cwd=root)
    return out.strip() if out else READ_ERROR


def ref_blob(root: Path, ref: str, rel: str) -> str | None:
    out = run("rev-parse", "--verify", "--quiet", f"{ref}:{rel}", cwd=root)
    return out.strip() if out else None


def ref_state(root: Path, ref: str, rel: str) -> tuple[str, str | None]:
    """("present", blob) / ("absent", None) / ("error", None) for `ref:rel`.

    `ls-tree` is the probe because it separates the three answers cleanly: a
    missing path is empty output, an unreadable ref is a failed command, and the
    two must never be confused — "absent" publishes a removal.
    """
    if not resolves(root, ref):
        return "error", None
    listed = run("ls-tree", "-z", ref, "--", rel, cwd=root)
    if listed is None:
        return "error", None
    record = listed.split("\0", 1)[0].strip() if listed.strip() else ""
    if not record:
        return "absent", None
    fields = record.split()
    if len(fields) < 3:
        return "error", None
    if run("cat-file", "-t", fields[2], cwd=root) is None:
        return "error", None  # a damaged object is unreadable, not readable content
    return "present", fields[2]


def ref_match(root: Path, ref: str, rel: str, blob: str | None) -> str:
    """YES/NO/UNKNOWN: does `ref` hold exactly the content a publish would carry?

    For a deletion the content is absence, so the ref must lack the path. An
    unreadable ref is UNKNOWN, never NO — that is what keeps a note another ref
    already holds out of the orphan set.
    """
    state, held = ref_state(root, ref, rel)
    if state == "error":
        return UNKNOWN
    if blob is None:
        return YES if state == "absent" else NO
    if state == "absent":
        return NO
    return YES if held == blob else NO


def parse_prs(items: list[str]) -> list[tuple[int, str]]:
    prs = []
    for item in items:
        number, _, branch = item.partition("=")
        if not branch or not number.isdigit():
            raise ValueError(f"expected <number>=<branch>, got {item!r}")
        prs.append((int(number), branch))
    return prs


def discover_prs(root: Path) -> tuple[list[tuple[int, str]], str]:
    """Open memories pull requests, or why they could not be listed."""
    if not has_origin(root):
        if (run("remote", cwd=root) or "").split():
            return [], "the remote is not named origin: open pull requests were not listed"
        return [], ""  # no remote at all: no pull request can stand against this checkout
    stdout, problem = gh(
        "pr",
        "list",
        "--state",
        "open",
        "--limit",
        str(PR_LIMIT + 1),
        "--json",
        "number,headRefName,title",
        cwd=root,
    )
    if stdout is None:
        return [], problem
    try:
        payload = json.loads(stdout)
    except ValueError:
        return [], "gh returned no parseable pull-request list"
    if not isinstance(payload, list):
        return [], "gh returned no usable pull-request list"
    if len(payload) > PR_LIMIT:
        # A full page cannot prove a standing pull request is absent.
        return [], (
            f"more than {PR_LIMIT} open pull requests: a memories pull request may be "
            "beyond the page, so nothing is proven"
        )
    prs = []
    for pr in payload:
        if not isinstance(pr, dict) or pr.get("title") not in MEMORY_TITLES:
            continue
        try:
            prs.append((int(pr["number"]), str(pr["headRefName"])))
        except (KeyError, TypeError, ValueError):
            return [], "gh returned an unusable pull-request row"
    return sorted(prs), ""


def scan(
    root: Path,
    prs: list[tuple[int, str]],
    prs_known: bool = True,
    vault: str = VAULT,
    store: str = STORE,
) -> Residue:
    """Classify every dirty vault path.

    `prs` are the open memories publishes; `prs_known` says whether that list was
    read completely. An incomplete list makes every candidate unproven, because
    an unlisted pull request may already hold it.
    """
    residue = Residue(root=root)
    name, problem = default_branch(root)
    if problem:
        residue.degraded.append(problem)
        base_known = False
        base = ""
    else:
        # The base moves too: an unfetched origin/<default> reports a merged note
        # as unpublished, exactly as a stale memories branch would.
        gap = fetch_ref(root, name)
        base_known = not gap
        base = f"origin/{name}"
        if gap:
            residue.degraded.append(gap)
    if not prs_known:
        residue.degraded.append(
            "open memories pull requests were not listed: nothing is proven unpublished"
        )
    usable: list[tuple[int, str]] = []
    for number, branch in prs:
        gap = fetch_ref(root, branch)
        if gap:
            residue.degraded.append(gap)
            continue
        usable.append((number, branch))
    prs_complete = prs_known and len(usable) == len(prs)

    entries = status_entries(root, [vault, store])
    if entries is None:
        residue.degraded.append("git status failed: nothing is proven about the vault")
        return residue

    for raw in entries:
        entry = Entry(raw.path, raw.state, stream_of(raw.path, vault, store))
        if entry.state == "conflicted":
            # An unresolved merge is not memory content, whatever the refs say.
            residue.unknown.append(entry)
            continue
        blob = worktree_blob(root, entry.path)
        if blob == READ_ERROR:
            residue.unknown.append(entry)
            continue
        head_state, head_blob = ref_state(root, "HEAD", entry.path)
        if head_state == "error":
            residue.unknown.append(entry)
            continue
        if blob is not None and blob == head_blob:
            continue  # staged-then-reverted: the working tree carries nothing new
        on_base = ref_match(root, base, entry.path, blob) if base_known else UNKNOWN
        if on_base == YES:
            residue.landed.append(entry)
            continue
        holder = None
        for number, branch in usable:
            if ref_match(root, f"origin/{branch}", entry.path, blob) == YES:
                holder = number
                break
            if ref_match(root, branch, entry.path, blob) == YES:
                holder = number
                break
        if holder is not None:
            residue.pending.append(Pending(entry.path, holder, entry.stream))
            continue
        if on_base == UNKNOWN or not prs_complete:
            residue.unknown.append(entry)
            continue
        residue.orphans.append(entry)
    return residue


def stream_of(path: str, vault: str, store: str) -> str:
    """Which group owns a path: the global store's repository or the project's vault."""
    return "global" if path.startswith(f"{store.rstrip('/')}/") else "vault"


def format_markdown(residue: Residue) -> str:
    lines = ["## Memory residue", ""]
    if residue.orphans:
        lines.append("**orphan** — unpublished, hand to `devbot:commit-memories`:")
        lines.extend(f"- `{e.path}` ({e.state})" for e in residue.orphans)
        lines.append("")
    if residue.pending:
        lines.append("**pending** — an open memories pull request holds them:")
        lines.extend(f"- `{p.path}` (PR #{p.pr})" for p in residue.pending)
        lines.append("")
    if residue.landed:
        lines.append("**landed** — on the default branch, pull to clear:")
        lines.extend(f"- `{e.path}` ({e.state})" for e in residue.landed)
        lines.append("")
    if residue.unknown:
        lines.append("**unknown** — a ref could not be read, so publish nothing:")
        lines.extend(f"- `{e.path}` ({e.state})" for e in residue.unknown)
        lines.append("")
    if not (residue.orphans or residue.pending or residue.landed or residue.unknown):
        if residue.degraded:
            lines.append("Nothing was proven: the sweep could not read every ref.")
        else:
            lines.append("No unpublished notes in the vault.")
        lines.append("")
    for gap in residue.degraded:
        lines.append(f"**degraded** — {gap}")
    return "\n".join(lines).rstrip() + "\n"


def format_json(residue: Residue) -> str:
    return (
        json.dumps(
            {
                "root": str(residue.root),
                "orphans": [
                    {"path": e.path, "state": e.state, "stream": e.stream}
                    for e in residue.orphans
                ],
                "pending": [
                    {"path": p.path, "pr": p.pr, "stream": p.stream}
                    for p in residue.pending
                ],
                "landed": [
                    {"path": e.path, "state": e.state, "stream": e.stream}
                    for e in residue.landed
                ],
                "unknown": [
                    {"path": e.path, "state": e.state, "stream": e.stream}
                    for e in residue.unknown
                ],
                "degraded": residue.degraded,
            },
            indent=2,
        )
        + "\n"
    )


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        prog="memory-residue",
        description="Report memory notes a checkout holds unpublished, pending or landed.",
    )
    parser.add_argument(
        "--cwd",
        default=".",
        help="checkout to classify — a directory or a registered project name (default: .)",
    )
    parser.add_argument("--vault", default=VAULT, help=f"vault dir (default: {VAULT})")
    parser.add_argument("--store", default=STORE, help=f"global store (default: {STORE})")
    parser.add_argument(
        "--pr",
        action="append",
        default=[],
        metavar="N=BRANCH",
        help="name an open memories pull request instead of asking gh",
    )
    parser.add_argument("--json", action="store_true", help="machine-readable output")
    args = parser.parse_args(argv)

    if args.cwd and resolve_project is not None:
        args.cwd = resolve_project.resolve_name_if_needed(args.cwd, "--cwd")

    try:
        prs = parse_prs(args.pr)
    except ValueError as error:
        parser.error(str(error))
    root = repo_root(args.cwd)
    prs_known = True
    if not prs:
        prs, problem = discover_prs(root)
        if problem:
            prs_known = False
            prs = []
    residue = scan(root, prs, prs_known, args.vault, args.store)
    for gap in residue.degraded:
        sys.stderr.write(f"WARN: {gap}\n")
    sys.stdout.write(format_json(residue) if args.json else format_markdown(residue))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
