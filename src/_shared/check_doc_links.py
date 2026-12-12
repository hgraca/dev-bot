#!/usr/bin/env python3
"""Dead links in the vault notes and skills.

    check_doc_links.py [--root PATH] [paths...]

Only an inline-destination link `[text](target)` is checked; a fenced block, a
site route, an anchor or a template marker is prose, not a reference. A line
showing an example link carries `<!-- doc-links: ignore -->`.
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys

FENCE = re.compile(r"^\s{0,3}(```|~~~)")

IGNORE = "<!-- doc-links: ignore -->"

UNRESOLVABLE = re.compile(r"[<>{}*$]|…|\.\.\.$")

SKIP_PREFIXES = ("#", "/")

LINE_SUFFIX = re.compile(r":\d+$")

SCHEME = re.compile(r"^[a-zA-Z][a-zA-Z0-9+.\-]*:")


def _destination(text: str) -> str:
    """The path out of a destination, without angle brackets or a title."""
    text = text.strip()
    if text.startswith("<"):
        end = text.find(">")
        return text[1:end] if end > 0 else ""
    words = text.split()
    return words[0] if words else ""


def _destinations(line: str):
    """Yield every `](` destination in `line`, with nested parentheses balanced."""
    index = 0
    while True:
        marker = line.find("](", index)
        if marker < 0:
            return
        start = index = marker + 2
        depth = 0
        pos = start
        while pos < len(line):
            char = line[pos]
            if char == "\\":
                pos += 2
                continue
            if char == "(":
                depth += 1
            elif char == ")":
                if depth == 0:
                    yield _destination(line[start:pos])
                    index = pos + 1
                    break
                depth -= 1
            pos += 1
        else:
            return


def _is_checkable(target: str) -> bool:
    """True when `target` names a file this repository is expected to hold."""
    if not target or target.startswith(SKIP_PREFIXES):
        return False
    # A URI scheme (`ftp:`, `vscode:`, `urn:`) is not a path. The trailing `:12`
    # of a line reference comes off first, so it is not read as a scheme.
    if SCHEME.match(LINE_SUFFIX.sub("", target)):
        return False
    return not UNRESOLVABLE.search(target)


def _strip_anchor(target: str) -> str:
    for cut in ("#", "?"):
        target = target.split(cut, 1)[0]
    return LINE_SUFFIX.sub("", target)


def iter_links(text: str):
    """Yield `(line number, target)` for every real link in `text`."""
    in_fence = False
    for number, line in enumerate(text.splitlines(), start=1):
        if FENCE.match(line):
            in_fence = not in_fence
            continue
        if in_fence or IGNORE in line:
            continue
        for target in _destinations(line):
            if _is_checkable(target):
                yield number, target


def check_file(path: str, root: str):
    """Return `(line number, target)` for every link in `path` that resolves to nothing."""
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    directory = os.path.dirname(os.path.abspath(path))
    missing = []
    for number, target in iter_links(text):
        candidate = _strip_anchor(target)
        if not candidate:
            continue
        if os.path.exists(os.path.join(directory, candidate)):
            continue
        if os.path.exists(os.path.join(root, candidate)):
            continue
        missing.append((number, target))
    return missing


def _tracked(root: str):
    """Every path git tracks under `root`, relative names preserved."""
    result = subprocess.run(
        ["git", "-C", root, "ls-files", "-z"],
        capture_output=True,
        text=True,
        check=True,
    )
    return [name for name in result.stdout.split("\0") if name]


def repo_root(start: str) -> str:
    result = subprocess.run(
        ["git", "-C", start, "rev-parse", "--show-toplevel"],
        capture_output=True,
        text=True,
        check=True,
    )
    return result.stdout.strip()


def default_targets(root: str):
    """The vault notes and every skill definition, as tracked by git."""
    names = _tracked(root)
    vault = [n for n in names if n.startswith(".agents/memory/active/") and n.endswith(".md")]
    skills = [n for n in names if n.rsplit("/", 1)[-1] == "SKILL.md"]
    return [os.path.join(root, n) for n in vault + skills]


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("paths", nargs="*", help="files to check (default: vault + skills)")
    parser.add_argument("--root", default=".", help="repository root (default: .)")
    args = parser.parse_args(argv)

    root = repo_root(args.root)
    targets = args.paths or default_targets(root)
    if not targets:
        print("ERROR: no vault notes or SKILL.md files found — git ls-files returned nothing")
        return 1

    failures = 0
    for path in targets:
        for number, target in check_file(path, root):
            where = os.path.relpath(os.path.abspath(path), root)
            print(f"{where}:{number}: unresolved link -> {target}  (example? add {IGNORE})")
            failures += 1

    if failures:
        print(f"  doc links: {failures} unresolved")
        return 1
    print(f"  doc links: {len(targets)} files clean")
    return 0


if __name__ == "__main__":
    sys.exit(main())
