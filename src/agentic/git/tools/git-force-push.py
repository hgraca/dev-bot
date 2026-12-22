#!/usr/bin/env python3
"""git-force-push — the only route an agent has to a force-push.

Two gates, both independent of the caller's intent:

1. The owning project must set `workspace.allow_force_push: true` (project
   config first, then the global one, honouring the polyrepo's governing
   config in a polyrepo session). Absent or false refuses.
2. The target can never be the repository's default branch. It is refused by
   name for `main` / `master`, and otherwise read from the push destination
   itself with `ls-remote --symref` — the resolved push URL, so a
   `pushInsteadOf` or `pushurl` redirect is what gets checked. A destination
   that cannot be queried, names no branch, or pushes to several places refuses
   the push: an unvalidated default is not a safe one.

The push is always leased to the head the caller captured
(`--force-with-lease=<branch>:<expect>`), never a bare `--force`, and never a
lease compared against this checkout's remote-tracking ref: that ref goes stale
the moment anyone fetches the branch, and git then runs the push unforced.

A successful push reports the branch and remote, then the `git ls-remote` line
the push destination now holds and the head it names — read from the push URL,
so a `pushurl` redirect cannot report another repository's head. A remote named
by URL is resolved to the destination git rewrites it to, and refused when that
rewrite makes the destination unknowable. `--silent`
skips all of it; failures still report on stderr. Any userinfo in a URL is
redacted, so a token in the remote never reaches the caller's output.

Exit codes: 0 pushed, 1 git failed, 2 usage, 3 the config gate refused,
4 the target is a protected branch, 5 HEAD is detached, 6 the push destination
could not be validated (no default branch, or several destinations from one
remote).

Usage:
    git-force-push.py --cwd /path/to/worktree --expect <remote-head-sha>
    git-force-push.py --cwd <repo> --branch feat/x --expect <sha> --remote origin
    git-force-push.py --cwd <repo> --branch feat/x --expect <sha> --silent
    git-force-push.py --cwd <child> --session-root <polyrepo> --expect <sha>
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import subprocess
import sys

EXIT_OK = 0
EXIT_GIT = 1
EXIT_USAGE = 2
EXIT_GATE = 3
EXIT_PROTECTED = 4
EXIT_NO_BRANCH = 5
EXIT_UNKNOWN_DEFAULT = 6

# Names that are the default branch on the overwhelming majority of repositories.
# They are refused without asking the remote, so the common case needs no network
# and an unset remote HEAD cannot leave them unprotected.
PROTECTED_NAMES = ("main", "master")

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[3] / "_shared"))

import resolve_project  # noqa: E402


def git(args: list[str], cwd: str) -> tuple[str, int, str]:
    try:
        result = subprocess.run(
            ["git", *args], capture_output=True, text=True, timeout=120, cwd=cwd
        )
        return result.stdout.strip(), result.returncode, result.stderr.strip()
    except FileNotFoundError:
        return "", 1, "git not found"
    except subprocess.TimeoutExpired:
        return "", 1, "git timed out"


def common_dir(cwd: str) -> str:
    out, rc, _ = git(["rev-parse", "--path-format=absolute", "--git-common-dir"], cwd)
    if rc != 0 or not out:
        out, rc, _ = git(["rev-parse", "--git-common-dir"], cwd)
        if rc != 0 or not out:
            return ""
        if not os.path.isabs(out):
            out = os.path.join(os.path.abspath(cwd), out)
    return os.path.realpath(out)


def project_root(cwd: str) -> str:
    """The project whose switch binds this push.

    The registered owner is resolved from the path being acted on — the same
    rule `project-for-path` follows — never from the git toplevel: one checkout
    can hold several registered projects, and the inner one is the owner. A
    linked worktree is inside its project's checkout, so the same lookup finds
    it. Only an unregistered checkout falls back to its git root.
    """
    owner = resolve_project.resolve_project(
        cwd, resolve_project.load_projects(resolve_project.default_config())
    )
    if owner:
        return os.path.realpath(owner)
    common = common_dir(cwd)
    if common and os.path.basename(common) == ".git":
        return os.path.dirname(common)
    top, rc, _ = git(["rev-parse", "--show-toplevel"], cwd)
    return top if rc == 0 and top else os.path.abspath(cwd)


def allow_force_push(root: str, session_root: str = ""):
    """The raw config value, so a refusal can show what was actually read."""
    return resolve_project.resolve_setting(
        resolve_project.default_config(),
        root,
        "allow_force_push",
        False,
        section="workspace",
        session_root=session_root,
    )


def current_branch(cwd: str) -> str:
    out, rc, _ = git(["symbolic-ref", "--short", "HEAD"], cwd)
    return out if rc == 0 else ""


def branch_exists(branch: str, cwd: str) -> bool:
    _, rc, _ = git(["rev-parse", "--verify", "--quiet", f"refs/heads/{branch}"], cwd)
    return rc == 0


def push_targets(remote: str, cwd: str) -> tuple[list[str], bool]:
    """The URL(s) `git push <remote>` actually reaches, and whether it was a URL.

    `git remote get-url --push --all` is the resolved answer: it applies
    `remote.<name>.pushurl`, `url.<base>.pushInsteadOf` rewriting, and lists
    every destination one push fans out to. Reading the raw config missed the
    rewrite, so the gate could validate the fetch URL while the push went
    elsewhere. A `--remote` given as a URL or path is not a remote name, so it
    is its own destination — `resolve_direct_push_url` then applies the
    rewrites git would make to it, which `get-url` cannot report.
    """
    out, rc, _ = git(["remote", "get-url", "--push", "--all", remote], cwd)
    if rc == 0 and out:
        return [line.strip() for line in out.splitlines() if line.strip()], False
    return [remote], True


def push_rewrite(target: str, cwd: str) -> str:
    """Why a `pushInsteadOf` rule sends this URL elsewhere, or "" if none does.

    Git matches the rule against the URL as given, before any `insteadOf`, and
    lets it win — so a check made after the `insteadOf` lookup validates the
    repository the push skips.
    """
    out, rc, _ = git(["config", "--get-regexp", r"^url\..*\.pushinsteadof$"], cwd)
    if rc != 0 or not out:
        return ""
    for line in out.splitlines():
        _, _, prefix = line.partition(" ")
        if prefix and target.startswith(prefix):
            return f"url.*.pushInsteadOf rewrites {prefix} at push time"
    return ""


def resolve_direct_push_url(target: str, cwd: str) -> tuple[str, str]:
    """Where a URL argument is really pushed to, or ("", why it is unknowable).

    `pushInsteadOf` is checked first, on the URL as given, because git prefers
    it. `insteadOf` is then answered by `ls-remote --get-url` without a network
    round trip, and its answer is the push destination: git does not chain the
    two, so that answer is final.
    """
    why = push_rewrite(target, cwd)
    if why:
        return "", why
    rewritten, rc, _ = git(["ls-remote", "--get-url", target], cwd)
    if rc == 0 and rewritten:
        target = rewritten
    return target, ""


def default_branch(target: str, cwd: str) -> tuple[str, str]:
    """The push destination's default branch right now, or ("", why unknown).

    The destination is asked, always: the local `refs/remotes/<remote>/HEAD` is a
    snapshot taken at clone time, `git fetch` never refreshes it, and it names
    the fetch remote — none of which says what the push destination's default is
    now. A destination that cannot be queried therefore refuses the push rather
    than falling back to a snapshot that may be stale.
    """
    out, rc, err = git(["ls-remote", "--symref", target, "HEAD"], cwd)
    if rc != 0:
        return "", err or "the destination did not answer"
    for line in out.splitlines():
        if not line.startswith("ref:"):
            continue
        ref = line.split()[1]
        if ref.startswith("refs/heads/"):
            return ref.removeprefix("refs/heads/"), ""
        # A HEAD pointing outside refs/heads names no branch, so the default
        # branch is undetermined — not "safe".
        return "", f"HEAD points at {ref}, not a branch"
    return "", "the destination named no HEAD"


def lease(branch: str, expect: str) -> str:
    """The leased push, pinned to the head the caller captured.

    The key must be the short branch name, identical to the refspec destination:
    a fully-qualified key can end up unassociated with the pushed ref, and git
    then runs the push unforced.
    """
    return f"--force-with-lease={branch}:{expect}"


def expect_value(raw: str) -> str:
    """A captured object id, or the empty string for a branch not yet pushed.

    A ref name (`origin/feat/x`) is refused: git resolves it, so after a fetch
    it names the colleague's tip and the lease protects nothing. The widest
    object id git uses is 64 hex characters (SHA-256 repositories), so both
    formats are accepted.
    """
    if raw == "" or re.fullmatch(r"[0-9a-fA-F]{7,64}", raw):
        return raw
    raise argparse.ArgumentTypeError(
        f"{raw!r} is not a commit sha — pass the id `git rev-parse origin/<branch>` printed, "
        "or '' when the branch is not pushed yet"
    )


def redact_credentials(text: str) -> str:
    """A URL's userinfo can carry a token, so it is never echoed back."""
    return re.sub(r"(://)[^/@\s]+@", r"\1***@", text)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Force-push a branch, gated")
    parser.add_argument(
        "--cwd",
        default=os.getcwd(),
        help="repository or worktree, or a registered project name",
    )
    parser.add_argument("--branch", default=None, help="branch to push (default: HEAD)")
    parser.add_argument("--remote", default="origin", help="remote to push to")
    parser.add_argument(
        "--expect",
        required=True,
        type=expect_value,
        help="the remote head this push is leased to (git rev-parse <remote>/<branch>), or '' when not pushed yet",
    )
    parser.add_argument(
        "--session-root",
        default="",
        help="the checkout the session runs in (default: env, then cwd)",
    )
    parser.add_argument(
        "--silent",
        action="store_true",
        help="print nothing when the push succeeds",
    )
    args = parser.parse_args(argv)

    args.cwd = resolve_project.resolve_name_if_needed(args.cwd, "--cwd")

    if not os.path.isdir(args.cwd):
        print(f"ERROR: not a directory: {args.cwd}", file=sys.stderr)
        return EXIT_USAGE
    if args.session_root and not os.path.isdir(args.session_root):
        print(
            f"ERROR: --session-root is not a directory: {args.session_root}",
            file=sys.stderr,
        )
        return EXIT_USAGE

    _, rc, err = git(["rev-parse", "--git-dir"], args.cwd)
    if rc != 0:
        print(f"ERROR: not a git repository: {args.cwd}: {err}", file=sys.stderr)
        return EXIT_USAGE

    branch = args.branch or current_branch(args.cwd)
    if not branch:
        print("ERROR: no branch to push — HEAD is detached; name one with --branch", file=sys.stderr)
        return EXIT_NO_BRANCH
    if not branch_exists(branch, args.cwd):
        print(f"ERROR: no local branch {branch}", file=sys.stderr)
        return EXIT_USAGE

    root = project_root(args.cwd)
    allowed = allow_force_push(root, args.session_root)
    if allowed is not True:
        print(
            f"ERROR: force push is disabled for {root} — set "
            f'"workspace": {{ "allow_force_push": true }} in its .devbot.project.jsonc '
            f"(read: {json.dumps(allowed)})",
            file=sys.stderr,
        )
        return EXIT_GATE

    if branch in PROTECTED_NAMES:
        print(
            f"ERROR: {branch} is a protected branch — force push is never allowed there",
            file=sys.stderr,
        )
        return EXIT_PROTECTED

    # An unknown default branch is not evidence of safety: refuse rather than
    # let an unreadable remote turn into a force-push of its default branch.
    targets, direct = push_targets(args.remote, args.cwd)
    if len(targets) != 1:
        print(
            f"ERROR: remote {redact_credentials(args.remote)!r} has {len(targets)} push destinations "
            f"({', '.join(redact_credentials(t) for t in targets)}) — the default branch cannot be validated; "
            "refusing the force push",
            file=sys.stderr,
        )
        return EXIT_UNKNOWN_DEFAULT
    push_url = targets[0]
    if direct:
        push_url, unknowable = resolve_direct_push_url(push_url, args.cwd)
        if not push_url:
            print(
                f"ERROR: the push destination of {redact_credentials(args.remote)!r} cannot be "
                f"validated ({redact_credentials(unknowable)}) — refusing the force push",
                file=sys.stderr,
            )
            return EXIT_UNKNOWN_DEFAULT
    default, why = default_branch(push_url, args.cwd)
    if not default:
        print(
            f"ERROR: cannot determine the default branch of remote {redact_credentials(args.remote)!r} "
            f"({redact_credentials(why)}) — refusing the force push",
            file=sys.stderr,
        )
        return EXIT_UNKNOWN_DEFAULT
    if branch == default:
        print(
            f"ERROR: {branch} is the default branch of {redact_credentials(args.remote)!r} — "
            "force push is never allowed there",
            file=sys.stderr,
        )
        return EXIT_PROTECTED

    out, rc, err = git(
        ["push", lease(branch, args.expect), args.remote, branch], args.cwd
    )
    if rc != 0:
        print(f"ERROR: git push failed: {redact_credentials(err or out)}", file=sys.stderr)
        return EXIT_GIT

    if args.silent:
        return EXIT_OK

    destination = push_url if direct else args.remote
    print(f"force-pushed {branch} to {redact_credentials(destination)}", flush=True)
    listing, ls_rc, ls_err = git(
        ["ls-remote", push_url, f"refs/heads/{branch}"], args.cwd
    )
    if ls_rc != 0 or not listing:
        print(
            f"WARN: the push landed but the remote head could not be read: "
            f"{redact_credentials(ls_err) or 'the branch is not on the destination'}",
            file=sys.stderr,
        )
        return EXIT_OK
    print(listing)
    print(f"remote head: {listing.split()[0]}")
    return EXIT_OK


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
