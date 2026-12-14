#!/usr/bin/env python3
"""GitHub pull-request source adapter for the forensics module.

Verbs: ``meta`` (declare the adapter), ``doctor`` (is ``gh`` available and
authenticated?) and ``fetch`` (read a window on stdin, emit merged PRs).

All GitHub access goes through the machine's authenticated ``gh`` CLI — no token
handling here — and a merged PR's commit count comes from the GraphQL
``commits.totalCount`` field, so one paginated query covers a window without a
per-PR call.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import time

SOURCE = "github"
CAPABILITIES = ["pull-requests"]

_QUERY = """query($owner: String!, $name: String!, $q: String!, $cursor: String) {
  repository(owner: $owner, name: $name) { nameWithOwner }
  search(query: $q, type: ISSUE, first: 100, after: $cursor) {
    pageInfo { hasNextPage endCursor }
    nodes {
      ... on PullRequest {
        number
        author { login }
        createdAt
        mergedAt
        additions
        deletions
        changedFiles
        url
        commits { totalCount }
      }
    }
  }
}"""

_HOST_RE = re.compile(r"^(?:[a-z+]+://)?(?:[^@/]+@)?([^/:]+)[:/]", re.IGNORECASE)
_SLUG_RE = re.compile(r"[:/]([^/:]+/[^/:]+)$")


def _gh() -> str:
    return os.environ.get("FORENSICS_GH", "gh")


def _run(args: list) -> subprocess.CompletedProcess:
    return subprocess.run(args, capture_output=True, text=True)


# A paginated GraphQL search is answered with a 5xx often enough that a single
# attempt loses a whole repository's PR history. Auth and not-found errors are
# not retried: they do not get better by waiting.
_TRANSIENT = re.compile(r"HTTP (?:429|500|502|503|504)\b")


def _run_retry(args: list, attempts: int = 4) -> subprocess.CompletedProcess:
    for attempt in range(attempts):
        proc = _run(args)
        if proc.returncode == 0:
            return proc
        if not _TRANSIENT.search(proc.stderr or "") or attempt + 1 == attempts:
            return proc
        time.sleep(2 * (attempt + 1))
    return proc


def repo_slug(project: str) -> str:
    """The ``owner/repo`` slug from the project's ``origin`` remote.

    Only a ``github.com`` remote is accepted — another host or a local path is an
    error, so a non-GitHub checkout cannot silently cache an empty PR window.
    """
    proc = _run(["git", "-C", project, "remote", "get-url", "origin"])
    url = (proc.stdout or "").strip()
    host_match = _HOST_RE.match(url)
    if not host_match:
        raise RuntimeError("cannot resolve a GitHub slug from remote '%s'" % url)
    if host_match.group(1).lower() != "github.com":
        raise RuntimeError("remote '%s' is not on github.com" % url)
    match = _SLUG_RE.search(url)
    if not match:
        raise RuntimeError("cannot resolve a GitHub slug from remote '%s'" % url)
    slug = match.group(1)
    return slug[:-4] if slug.endswith(".git") else slug


def _date(value) -> str:
    """The ``YYYY-MM-DD`` part of an ISO-8601 timestamp."""
    raw = str(value or "").strip()[:10]
    if not re.match(r"^\d{4}-\d{2}-\d{2}$", raw):
        raise RuntimeError("not a date: %r" % (value,))
    return raw


def _shape(node: dict) -> dict:
    author = node.get("author") or {}
    commits = node.get("commits") or {}
    return {
        "number": node.get("number"),
        "author": author.get("login") or "",
        "created_at": node.get("createdAt") or "",
        "merged_at": node.get("mergedAt") or "",
        "commits": commits.get("totalCount") or 0,
        "added": node.get("additions") or 0,
        "deleted": node.get("deletions") or 0,
        "changed_files": node.get("changedFiles") or 0,
        "url": node.get("url") or "",
    }


def _merged_query(slug: str, since: str, until: str) -> str:
    return "repo:%s is:pr is:merged merged:%s..%s" % (slug, since, until)


def search_merged(slug: str, since: str, until: str) -> list:
    """Every PR merged in ``[since, until]``, across all pages.

    A renamed repo costs one retry: search ignores renames.
    """
    query = _merged_query(slug, since, until)
    prs = []
    cursor = None
    renamed = False
    while True:
        owner, _, name = slug.partition("/")
        args = [
            _gh(),
            "api",
            "graphql",
            "-f",
            "query=" + _QUERY,
            "-f",
            "owner=" + owner,
            "-f",
            "name=" + name,
            "-f",
            "q=" + query,
        ]
        if cursor:
            args += ["-f", "cursor=" + cursor]
        try:
            proc = _run_retry(args)
        except OSError as exc:
            raise RuntimeError("cannot run %s: %s" % (_gh(), exc))
        if proc.returncode != 0:
            raise RuntimeError((proc.stderr or "gh api graphql failed").strip())
        try:
            doc = json.loads(proc.stdout)
        except ValueError:
            raise RuntimeError("gh returned non-JSON")
        data = doc.get("data") or {}
        repository = data.get("repository")
        if not repository:
            raise RuntimeError("repository '%s' not found or not accessible" % slug)
        canonical = repository.get("nameWithOwner") or ""
        if canonical and canonical != slug and not renamed:
            slug, query, cursor, renamed = canonical, _merged_query(canonical, since, until), None, True
            prs = []
            continue
        page = data.get("search") or {}
        for node in page.get("nodes") or []:
            prs.append(_shape(node))
        info = page.get("pageInfo") or {}
        if not info.get("hasNextPage"):
            break
        cursor = info.get("endCursor")
        if not cursor:
            break
    return prs


def cmd_meta(argv: list) -> int:
    print(json.dumps({"source": SOURCE, "capabilities": CAPABILITIES}))
    return 0


def cmd_doctor(argv: list) -> int:
    binary = _gh()
    path = shutil.which(binary)
    if not path:
        print(json.dumps({"ok": False, "source": SOURCE, "error": "gh not found (%s)" % binary}))
        return 0
    version = ""
    proc = _run([binary, "--version"])
    if proc.returncode == 0 and proc.stdout:
        version = proc.stdout.splitlines()[0].strip()
    authenticated = _run([binary, "auth", "status"]).returncode == 0
    doc = {"ok": authenticated, "source": SOURCE, "engine": {"via": "host", "path": path, "version": version}}
    if not authenticated:
        doc["error"] = "gh is not authenticated"
    print(json.dumps(doc))
    return 0


def cmd_fetch(argv: list) -> int:
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        print(json.dumps({"ok": False, "error": "invalid JSON on stdin"}))
        return 1
    try:
        slug = repo_slug(payload.get("project") or ".")
        since = _date(payload.get("since"))
        until = _date(payload.get("until"))
        prs = search_merged(slug, since, until)
    except RuntimeError as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1
    print(json.dumps({"ok": True, "pull_requests": prs, "errors": []}))
    return 0


_HANDLERS = {"meta": cmd_meta, "doctor": cmd_doctor, "fetch": cmd_fetch}


def main(argv: list) -> int:
    if not argv:
        print("ERROR: no verb", file=sys.stderr)
        return 2
    handler = _HANDLERS.get(argv[0])
    if handler is None:
        print("ERROR: unknown verb '%s'" % argv[0], file=sys.stderr)
        return 2
    return handler(argv[1:])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
