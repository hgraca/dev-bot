#!/usr/bin/env python3
"""git-commit — stage the named paths and commit, in one call.

The corpus showed `git add <paths> → git commit` in 29% of sessions: two calls
for one act, with the path list typed once and the message the caller's input
either way. This stages exactly the paths given (never `-A`, never `.`) and
commits, optionally as a fixup against an earlier commit.

Exit codes: 0 committed, 1 git failed, 2 usage.

Usage:
    git-commit.py --message-file /tmp/msg.txt src/a.py src/b.py
    git-commit.py -m "fix: tidy the retry loop" -- src/a.py
    git-commit.py --fixup 3a3b3313 src/a.py
    git-commit.py --fixup amend:3a3b3313 src/a.py
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys

sys.path.insert(
    0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "_shared")
)
try:
    import resolve_project  # noqa: E402
except ImportError:  # a partial install keeps only the tool script
    resolve_project = None  # type: ignore[assignment]

EXIT_OK = 0
EXIT_GIT = 1
EXIT_USAGE = 2


def git(args: list[str], cwd: str | None = None) -> tuple[str, int, str]:
    try:
        result = subprocess.run(
            ["git", *args], capture_output=True, text=True, timeout=120, cwd=cwd
        )
        return result.stdout.strip(), result.returncode, result.stderr.strip()
    except FileNotFoundError:
        return "", 1, "git not found"
    except subprocess.TimeoutExpired:
        return "", 1, "git timed out"


def _index_paths(cwd: str | None, paths: list[str]) -> tuple[set[str], str]:
    """The named paths as git reports them, plus the repository root."""
    # Two calls: --show-prefix is an empty line at the root, and strip() drops it.
    prefix, rc, _ = git(["rev-parse", "--show-prefix"], cwd=cwd)
    top, rc_top, _ = git(["rev-parse", "--show-toplevel"], cwd=cwd)
    if rc != 0 or rc_top != 0 or not top:
        return {os.path.normpath(path) for path in paths}, os.path.abspath(cwd or ".")
    wanted: set[str] = set()
    for path in paths:
        if os.path.isabs(path):
            # Resolve the parents, keep the basename:
            # a tracked symlink is its own path, not its target.
            parent = os.path.realpath(os.path.dirname(path))
            resolved = os.path.join(parent, os.path.basename(path))
            wanted.add(os.path.normpath(os.path.relpath(resolved, os.path.realpath(top))))
        else:
            wanted.add(os.path.normpath(os.path.join(prefix.strip("/"), path)))
    return wanted, top


def rename_sources(cwd: str | None, paths: list[str]) -> list[str]:
    """Absolute paths of the old side of each staged rename the caller named."""
    out, rc, _ = git(["diff", "--cached", "--name-status", "-M", "-z"], cwd=cwd)
    if rc != 0:
        return []
    wanted, top = _index_paths(cwd, paths)
    fields = out.split("\0")
    sources: list[str] = []
    index = 0
    while index < len(fields) and fields[index]:
        status = fields[index]
        if status[0] in "RC":  # only a copy or a rename names two paths
            if index + 2 >= len(fields):
                break
            source, target = fields[index + 1], fields[index + 2]
            index += 3
            # A copy keeps its source; only a rename owns the old path.
            if status[0] == "R" and target in wanted:
                sources.append(os.path.join(top, source))
        else:
            index += 2
    return sources


def _committed(cwd: str | None, path: str) -> bool:
    """True when HEAD carries the path, even if it is gone from disk and index."""
    out, rc, _ = git(["ls-tree", "-r", "--name-only", "HEAD", "--", path], cwd=cwd)
    return rc == 0 and bool(out.strip())


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Stage named paths and commit")
    # Optional so a pathless reword: refusal reaches the caller, not argparse.
    parser.add_argument("paths", nargs="*", help="paths to stage (never -A)")
    parser.add_argument("--message-file", default=None, help="file holding the message")
    parser.add_argument(
        "-m",
        "--message",
        action="append",
        default=None,
        help="commit message inline — repeatable; each -m is one paragraph, as git joins them",
    )
    parser.add_argument(
        "--fixup",
        default=None,
        help="record a fixup for this commit — takes no -m/--message-file; "
        "amend:<sha> is accepted, reword:<sha> needs an editor",
    )
    parser.add_argument(
        "--whole-rename",
        action="store_true",
        help="also commit the old path of a staged rename you named the new side of",
    )
    parser.add_argument(
        "--cwd", default=None, help="repository directory or registered project name"
    )
    args = parser.parse_args(argv)

    if args.cwd and resolve_project is not None:
        args.cwd = resolve_project.resolve_name_if_needed(args.cwd, "--cwd")

    if args.fixup and args.fixup.startswith("reword:"):
        print(
            "ERROR: --fixup reword:<sha> takes no paths and needs an editor — "
            "run git commit --fixup=reword:<sha>",
            file=sys.stderr,
        )
        return EXIT_USAGE
    if args.fixup and (args.message_file or args.message):
        print("ERROR: --fixup writes its own message; drop -m and --message-file", file=sys.stderr)
        return EXIT_USAGE
    if not args.paths:
        print("ERROR: name at least one path to stage", file=sys.stderr)
        return EXIT_USAGE
    if not args.fixup and bool(args.message_file) == bool(args.message):
        print("ERROR: give exactly one of --message-file or -m", file=sys.stderr)
        return EXIT_USAGE
    if args.message is not None and not "".join(args.message).strip():
        print("ERROR: the commit message is empty", file=sys.stderr)
        return EXIT_USAGE
    if args.message_file:
        try:
            with open(args.message_file, encoding="utf-8") as handle:
                if not handle.read().strip():
                    print("ERROR: message file is empty", file=sys.stderr)
                    return EXIT_USAGE
        except OSError as exc:
            print(f"ERROR: cannot read message file: {exc}", file=sys.stderr)
            return EXIT_USAGE

    # A directory pathspec stages everything under it — the whole-tree commit
    # this tool promises never to make.
    for path in args.paths:
        resolved = path if not args.cwd else os.path.join(args.cwd, path)
        if path in ("", ".", "./", "..") or path.endswith("/") or os.path.isdir(resolved):
            print(
                f"ERROR: refusing a whole-tree pathspec: {path!r} — name the files",
                file=sys.stderr,
            )
            return EXIT_USAGE

    # Read the index before staging: a foreign entry staged by someone else
    # cannot be paired with a name this caller has not added yet. Opt-in
    # only: the index cannot tell your move from another agent's.
    extra: list[str] = []
    if args.whole_rename:
        here = os.path.abspath(args.cwd or os.getcwd())
        named = {os.path.normpath(os.path.join(here, path)) for path in args.paths}
        extra = [path for path in rename_sources(args.cwd, args.paths) if path not in named]

    # A path already removed (git rm, or a move whose old side is staged) is not
    # on disk, so git add refuses it — but the commit pathspec below still carries
    # the staged deletion. Only a path git never carried falls through to add.
    # add -u: git add refuses a tracked, ignored path
    # (e.g. the vault under an ignoring repo).
    tracked: list[str] = []
    new: list[str] = []
    for path in args.paths:
        here = path if not args.cwd else os.path.join(args.cwd, path)
        if os.path.lexists(here):
            (tracked if _committed(args.cwd, path) else new).append(path)
        elif not _committed(args.cwd, path):
            new.append(path)
    for flags, paths in ((["-u"], tracked), ([], new)):
        if not paths:
            continue
        _, rc, err = git(["add", *flags, "--", *paths], cwd=args.cwd)
        if rc != 0:
            print(f"ERROR: git add failed: {err}", file=sys.stderr)
            return EXIT_GIT

    if args.fixup:
        commit_args = ["commit", "--fixup", args.fixup]
        if args.fixup.startswith("amend:"):
            # git opens an editor for amend:; an agent has none.
            commit_args.append("--no-edit")
    elif args.message_file:
        commit_args = ["commit", "-F", args.message_file]
    else:
        # argparse keeps one -m; git joins each as a paragraph.
        # Pass each through instead of dropping the subject.
        commit_args = ["commit"]
        for message in args.message or []:
            commit_args += ["-m", message]
    # The old path is the other half of the caller's own move; without it the
    # pathspec commits the new name and strands the deletion.
    out, rc, err = git([*commit_args, "--", *args.paths, *extra], cwd=args.cwd)
    if rc != 0:
        print(f"ERROR: git commit failed: {err or out}", file=sys.stderr)
        return EXIT_GIT

    sha, _, _ = git(["rev-parse", "--short", "HEAD"], cwd=args.cwd)
    subject, _, _ = git(["log", "-1", "--format=%s"], cwd=args.cwd)
    print(f"{sha} {subject}")
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
