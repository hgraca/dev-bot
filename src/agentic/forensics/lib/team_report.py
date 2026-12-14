#!/usr/bin/env python3
"""Portfolio (team) forensics report across several repos.

Collects per-repo commit, pull-request and line-churn activity, folds author
identities, separates automation from people, optionally mines the busiest
repos for hotspots/coupling/bus-factor, and writes one Markdown file with an
empty ``## Analysis & recommendations`` section for the agent to fill in.

Usage:
  team_report.py --repos core,hotels-api --root <dir> \
    --since YYYY-MM-DD --until YYYY-MM-DD --out <file.md> \
    [--mine-top N] [--no-mine] [--identities <json>] [--forensics <script>]

Exit codes: 0 ok, 1 failure, 2 usage.

The numbers are the tool's: `forensics commits|prs|mine|analyse` produce them,
and this script only aggregates. Nothing here re-derives a metric.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys

TEST_RE = re.compile(
    r"(^|/)(tests?|__tests__|cypress)/"
    r"|(_test\.go|Test\.(php|java|kt)"
    r"|\.(test|spec|cy)\.(ts|tsx|js|jsx))$"
)
BOT_EMAILS = {
    "github-actions[bot]@users.noreply.github.com": "GitHub Actions (CI)",
    "49699333+dependabot[bot]@users.noreply.github.com": "Dependabot",
    "198982749+copilot@users.noreply.github.com": "Copilot SWE agent",
}
BOT_LOGIN_LABELS = {
    "dependabot": "Dependabot",
    "github-actions": "GitHub Actions (CI)",
    "copilot-swe-agent": "Copilot SWE agent",
}


def _bot_login_label(login):
    """A bot PR author, folded onto the same label its commit email produces."""
    base = login[:-5] if login.endswith("[bot]") else login
    return BOT_LOGIN_LABELS.get(base, base + " (bot)")


def fail(message, code=1):
    print("ERROR: " + message, file=sys.stderr)
    return code


def run(args, cwd=None):
    return subprocess.run(args, cwd=cwd, capture_output=True, text=True)


class Forensics:
    """Thin wrapper over the module's own CLI — one source of every metric."""

    def __init__(self, script):
        self.script = script

    def _call(self, *args):
        return run(["bash", self.script] + list(args))

    def json(self, *args):
        """Run a forensics command and parse its JSON.

        A non-zero exit raises: mapping it to `{}` would report a failed mine as
        "0 commits", which is the one wrong number a report cannot recover from.
        """
        proc = self._call(*args)
        if proc.returncode != 0:
            raise RuntimeError((proc.stderr or "forensics %s failed" % args[0]).strip())
        try:
            doc = json.loads(proc.stdout or "")
        except ValueError:
            raise RuntimeError("forensics returned non-JSON")
        if not isinstance(doc, dict):
            raise RuntimeError("forensics returned JSON without a status object")
        return doc

    def commits(self, repo, since, until):
        return self.json("commits", repo, "--since", since, "--until", until,
                         "--format", "json")

    def prs(self, repo, since, until):
        """Merged PRs, in one call.

        The source adapter owns the retry — four attempts with backoff on a
        transient 5xx — so a loop here would turn one outage into sixteen calls
        per repo and repeat the pages that already succeeded.
        """
        doc = self.json("prs", repo, "--since", since, "--until", until, "--format", "json")
        if not doc.get("ok"):
            raise RuntimeError(doc.get("error") or "prs failed")
        return doc

    def ensure_engines(self, project):
        """Provision each engine `doctor` reports missing for a language this repo uses.

        Engines live under the checkout's `storage/forensics/`, so a fresh worktree
        has none. Two bounds matter: provision only languages the repo actually
        contains, and stop after one attempt per language — a project that pins an
        unsupported TypeScript keeps resolving its own engine, and retrying cannot
        change that.
        """
        present = self._languages_present(project)
        tried = set()
        for _ in range(4):
            # doctor exits 1 when a language is broken; its JSON still carries the
            # per-plugin hint, which is the actionable half of the message.
            proc = self._call("doctor", "--project", project, "--format", "json")
            try:
                doc = json.loads(proc.stdout or "{}")
            except ValueError:
                raise RuntimeError((proc.stderr or "doctor failed").strip())
            broken = [d for d in doc.get("doctor") or [] if not d.get("ok")]
            missing = [d.get("lang") for d in broken if d.get("lang") in present]
            if not missing:
                return
            # A project-pinned engine outranks the scratch one, so provisioning
            # cannot help; a stale scratch engine is replaced by it.
            blocked = [d for d in broken if d.get("lang") in missing
                       and "not supported" in (d.get("error") or "")
                       and (d.get("engine") or {}).get("via") == "project"]
            if blocked:
                # Bumping the scratch engine cannot outrank the project's own one.
                raise RuntimeError("; ".join(
                    "%s: %s%s" % (d.get("lang"), d.get("error"),
                                  " (%s)" % d["hint"] if d.get("hint") else "")
                    for d in blocked))
            fresh = [lang for lang in missing if lang not in tried]
            if not fresh:
                raise RuntimeError("; ".join(
                    "%s: %s%s" % (d.get("lang"), d.get("error"), " (%s)" % d["hint"] if d.get("hint") else "")
                    for d in broken if d.get("lang") in missing) or "engine unavailable")
            for lang in fresh:
                tried.add(lang)
                done = self._call("provision", "--lang", lang)
                if done.returncode != 0:
                    raise RuntimeError((done.stderr or "provision failed").strip()[-300:])
        raise RuntimeError("language engines still missing after provisioning")

    @staticmethod
    def _languages_present(project):
        """The languages the repo's tracked files put in play."""
        suffixes = {".php": "php", ".go": "go", ".java": "java", ".ts": "ts",
                    ".tsx": "ts", ".js": "ts", ".jsx": "ts", ".mjs": "ts", ".cjs": "ts"}
        files = run(["git", "-C", project, "ls-files"]).stdout.splitlines()
        return {suffixes[os.path.splitext(f)[1]] for f in files
                if os.path.splitext(f)[1] in suffixes}

    def mine(self, repo, since, until, db):
        """Mine, returning the warnings; raise on a mine that produced no units.

        An empty hotspot table reads as "nothing to see", so the doc's `ok` is
        honoured rather than the exit code: a mine that extracted nothing still
        wrote a store.
        """
        proc = self._call("mine", repo, "--since", since, "--until", until,
                          "--db", db, "--granularity", "unit", "--trends",
                          "--format", "json")
        try:
            doc = json.loads(proc.stdout or "")
        except ValueError:
            raise RuntimeError("mine returned non-JSON: %s" % " ".join(
                (proc.stderr or proc.stdout or "").split())[:200])
        if proc.returncode != 0 or doc.get("ok") is False:
            # errors carries the summary, warnings the per-plugin cause; the
            # report is only useful if it names the cause it was given.
            detail = list(doc.get("errors") or []) + list(doc.get("warnings") or [])
            # Plugin stderr arrives verbatim, newlines included; the message is
            # rendered into one markdown italic line, so flatten and bound it.
            reason = "; ".join(" ".join(str(d).split()) for d in detail[:4])
            reason = reason or " ".join((proc.stderr or "").split())[:400]
            raise RuntimeError(reason or "mine failed")
        return ["WARN: " + w for w in doc.get("warnings") or []]

    def view(self, db, view, top=None):
        args = ["analyse", db, "--view", view, "--format", "json"]
        if top:
            args += ["--top", str(top)]
        return self.json(*args)


BOT_LABELS = set(BOT_EMAILS.values())


def load_identities(path):
    """(folded map, extra automation labels) from an identity JSON.

    ``_automation`` lists canonical names that are people-shaped but automated
    (a service account, an agent) — the tool cannot know those on its own.
    """
    if not path:
        return {}, set()
    try:
        with open(path) as handle:
            raw = json.load(handle)
    except OSError as exc:
        raise RuntimeError("cannot read %s: %s" % (path, exc.strerror or exc))
    except ValueError as exc:
        raise RuntimeError("%s is not valid JSON: %s" % (path, exc))
    if not isinstance(raw, dict):
        raise RuntimeError("%s must hold a JSON object mapping names to aliases" % path)
    folded = {}
    for canonical, spec in raw.items():
        if canonical.startswith("_"):
            continue
        folded[canonical] = {
            "emails": {e.lower() for e in spec.get("emails", [])},
            "logins": {l.lower() for l in spec.get("logins", [])},
        }
    claimed = {}
    for canonical, spec in folded.items():
        for alias in spec["emails"] | spec["logins"]:
            if alias in claimed and claimed[alias] != canonical:
                raise RuntimeError(
                    "identity %r is claimed by both %r and %r — fix %s"
                    % (alias, claimed[alias], canonical, path))
            claimed[alias] = canonical
    return folded, set(raw.get("_automation") or [])


def owner_of(kind, value, folded):
    low = value.lower()
    key = "emails" if kind == "email" else "logins"
    for canonical, spec in folded.items():
        if low in spec[key]:
            return canonical
    if kind == "email":
        if low in BOT_EMAILS:
            return BOT_EMAILS[low]
        return low.split("@")[0] + " (bot)" if "[bot]" in low else low
    if value.endswith("[bot]") or value in BOT_LOGIN_LABELS:
        return _bot_login_label(value)
    return value


def resolve_exclusions(raw, folded):
    """Map names, addresses and logins onto the identity keys they name.

    A user names a person the way they know them; the report keys on the folded
    identity, so an address or login has to be resolved through the same fold
    before it can match.
    """
    out = set()
    for item in raw:
        value = (item or "").strip()
        if not value:
            continue
        if "@" in value:
            out.add(owner_of("email", value.lower(), folded))
        else:
            out.add(value)
            out.add(owner_of("login", value, folded))
    return out


def is_automation(who, extra=()):
    return who in extra or who in BOT_LABELS or who.endswith("(bot)")


def _day_bounds(value, end):
    """A bare date to a full UTC instant.

    git resolves a date-only bound to the current time of day, silently dropping
    the window's first day (forensics-lib.py:514 documents the same trap). The
    forensics subcommands resolve it themselves; this is the only git call that
    does not go through them.
    """
    if len(value) == 10:
        return value + ("T23:59:59+00:00" if end else "T00:00:00+00:00")
    return value


def loc(root, repo, since, until):
    """Lines added/removed per author, merges excluded."""
    out = run(["git", "-C", os.path.join(root, repo), "log",
               "--since=" + _day_bounds(since, end=False),
               "--until=" + _day_bounds(until, end=True), "--no-merges", "--numstat",
               "--format=C%x00%aN%x00%aE"]).stdout
    per_author, who = {}, None
    added = removed = files = 0
    for line in out.splitlines():
        if line.startswith("C\x00"):
            who = line.split("\x00")[2]
            continue
        if not line.strip() or who is None:
            continue
        parts = line.split("\t")
        if len(parts) != 3:
            continue
        a, d = parts[0], parts[1]
        entry = per_author.setdefault(who.lower(), {"added": 0, "removed": 0, "files": 0})
        for bucket, value in (("added", a), ("removed", d)):
            if value.isdigit():
                entry[bucket] += int(value)
                if bucket == "added":
                    added += int(value)
                else:
                    removed += int(value)
        entry["files"] += 1
        files += 1
    return per_author, {"added": added, "removed": removed, "files": files}


def median(values):
    values = sorted(v for v in values if v is not None)
    if not values:
        return None
    mid = len(values) // 2
    return values[mid] if len(values) % 2 else (values[mid - 1] + values[mid]) / 2.0


def label(values, who):
    """The canonical name from the identity file, else the git author name."""
    if values.get("canonical"):
        return who
    return values.get("display") or who


def fmt(value, digits=1, suffix=""):
    return "—" if value is None else f"{value:.{digits}f}{suffix}"


def suggest(people):
    """A first-draft fold: a noreply address and the login it names, nothing more.

    It joins only a GitHub noreply address to its own login. Two addresses that
    share a local part but differ in domain stay separate entries — merging them
    would combine two people, and an accepted draft would then report the wrong
    per-person totals. The login that shares no token with its email is left
    unnamed for the same reason.
    """
    groups = {}
    for who in sorted(people):
        if "@" not in who:
            continue
        local = who.split("@")[0]
        if who.endswith("@users.noreply.github.com") and "+" in local:
            key = local.split("+")[-1]
        else:
            key = who
        groups.setdefault(key, {"emails": [], "logins": []})["emails"].append(who)
    for who in sorted(people):
        if "@" in who:
            continue
        groups.setdefault(who, {"emails": [], "logins": []})["logins"].append(who)
    return groups


def build(args):
    repos = [r.strip() for r in args.repos.split(",") if r.strip()]
    folded, automation = load_identities(args.identities)
    excluded = resolve_exclusions((args.exclude or "").split(","), folded)

    tool = Forensics(args.forensics)
    people, seen = {}, {"emails": set(), "logins": set()}
    repo_stats = {}

    for repo in repos:
        path = os.path.join(args.root, repo)
        # A worktree or submodule has `.git` as a file, so ask git rather than stat.
        if run(["git", "-C", path, "rev-parse", "--git-dir"]).returncode != 0:
            fail("%s: not a git checkout at %s" % (repo, path))
            return None
        try:
            cdoc = tool.commits(path, args.since, args.until)
            pdoc = tool.prs(path, args.since, args.until)
        except RuntimeError as exc:
            fail("%s: %s" % (repo, exc))
            return None
        loc_by_author, loc_total = loc(args.root, repo, args.since, args.until)

        stat = {"commits": cdoc.get("total", {}).get("commits", 0),
                "prs": pdoc.get("total", {}).get("prs", 0),
                "added": loc_total["added"], "removed": loc_total["removed"],
                "contributors": {}}
        for author in cdoc.get("authors", []):
            email = author["author_email"].lower()
            seen["emails"].add(email)
            who = owner_of("email", email, folded)
            entry = people.setdefault(who, {"commits": 0, "prs": 0, "repos": set(),
                                            "chg_c": [], "chg_p": [], "ttm": [],
                                            "per_day_c": 0.0, "per_day_p": 0.0,
                                            "added": 0, "removed": 0, "files": 0})
            entry["commits"] += author["commits"]
            entry["repos"].add(repo)
            entry["chg_c"].append(author.get("median_changes_per_commit"))
            entry["per_day_c"] += author.get("commits_per_day") or 0.0
            entry.setdefault("display", author["author"])
            if who in folded:
                entry["canonical"] = True
            if not is_automation(who, automation):
                stat["contributors"][who] = stat["contributors"].get(who, 0) + author["commits"]
        for author in pdoc.get("authors", []):
            login = author["author"]
            seen["logins"].add(login)
            who = owner_of("login", login, folded)
            entry = people.setdefault(who, {"commits": 0, "prs": 0, "repos": set(),
                                            "chg_c": [], "chg_p": [], "ttm": [],
                                            "per_day_c": 0.0, "per_day_p": 0.0,
                                            "added": 0, "removed": 0, "files": 0})
            entry["prs"] += author["prs"]
            entry["repos"].add(repo)
            entry["chg_p"].append(author.get("median_changes_per_pr"))
            entry["ttm"].append(author.get("median_time_to_merge_hours"))
            entry["per_day_p"] += author.get("prs_per_day") or 0.0
        for email, values in loc_by_author.items():
            who = owner_of("email", email, folded)
            entry = people.setdefault(who, {"commits": 0, "prs": 0, "repos": set(),
                                            "chg_c": [], "chg_p": [], "ttm": [],
                                            "per_day_c": 0.0, "per_day_p": 0.0,
                                            "added": 0, "removed": 0, "files": 0})
            entry["repos"].add(repo)
            for bucket in ("added", "removed", "files"):
                entry[bucket] += values[bucket]
        repo_stats[repo] = stat

    for who in people:
        if who in folded:
            people[who]["canonical"] = True
    return people, {"seen": seen, "repos": repo_stats, "tool": tool,
                    "automation": automation, "excluded": excluded}


def _count(value: int, noun: str) -> str:
    return f"{value:,} {noun}" + ("" if value == 1 else "s")


def render(args, people, ctx):
    repo_stats, seen = ctx["repos"], ctx["seen"]
    excluded = ctx.get("excluded") or set()
    humans = {w: v for w, v in people.items()
              if not is_automation(w, ctx["automation"]) and w not in excluded}
    hc = sum(v["commits"] for v in humans.values())
    hp = sum(v["prs"] for v in humans.values())
    tc = sum(v["commits"] for v in people.values())
    tp = sum(v["prs"] for v in people.values())
    left_out = [(w, v) for w, v in people.items()
                if w in excluded and not is_automation(w, ctx["automation"])]
    ec = sum(v["commits"] for _, v in left_out)
    ep = sum(v["prs"] for _, v in left_out)
    fmt_loc = lambda v: f"{v:,}"

    out = [f"# Developer productivity — {', '.join(sorted(repo_stats))}", ""]
    out += [f"Window **{args.since} → {args.until}**. Source: `devbot tool forensics "
            f"commits` and `prs` per repo, `git --numstat` for line churn.", ""]
    out += ["## Headline", ""]
    out += [f"- **{fmt_loc(tc)} commits** and **{fmt_loc(tp)} merged PRs** across "
            f"{len(repo_stats)} repos."]
    if tc or tp:
        line = (f"- Human work: **{_count(hc, 'commit')} / {_count(hp, 'PR')}**; automation "
                f"accounts for {_count(tc - hc - ec, 'commit')} and {_count(tp - hp - ep, 'PR')}")
        if left_out:
            line += (f"; {_count(ec, 'commit')} / {_count(ep, 'PR')} from "
                     f"{len(left_out)} excluded developer"
                     + ("" if len(left_out) == 1 else "s"))
        out += [line + "."]
    if hc:
        top = max(humans.items(), key=lambda kv: kv[1]["commits"])
        out += [f"- Largest human contributor: **{label(top[1], top[0])}** — "
                f"{100.0 * top[1]['commits'] / hc:.1f} % of human commits, "
                f"{(100.0 * top[1]['prs'] / hp) if hp else 0:.1f} % of human PRs "
                f"(see Recommendations)."]
    out += ["", "## Per developer", ""]
    out += ["| Developer | Commits | % human commits | PRs | % PRs | Repos | "
            "Median changes/commit | Median changes/PR | Median hours to merge |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
    for who, v in sorted(humans.items(), key=lambda kv: -kv[1]["commits"]):
        out += [f"| {label(v, who)} | {v['commits']} | {100.0 * v['commits'] / hc if hc else 0:.1f} | "
                f"{v['prs']} | {100.0 * v['prs'] / hp if hp else 0:.1f} | {len(v['repos'])} | "
                f"{fmt(median(v['chg_c']), 0)} | {fmt(median(v['chg_p']), 0)} | "
                f"{fmt(median(v['ttm']))} |"]
    pct_c = "100" if hc else "0"
    pct_p = "100" if hp else "0"
    out += [f"| **Total (humans)** | **{hc}** | **{pct_c}** | **{hp}** | **{pct_p}** "
            f"| | | | |", ""]
    bots = [(w, v) for w, v in people.items()
            if is_automation(w, ctx["automation"]) and (v["commits"] or v["prs"])]
    if bots:
        out += ["### Automation (excluded above)", "", "| Identity | Commits | PRs |",
                "| --- | ---: | ---: |"]
        out += [f"| {w} | {v['commits']} | {v['prs']} |"
                for w, v in sorted(bots, key=lambda kv: -kv[1]["commits"])]
        out += [""]
    if left_out:
        out += ["Excluded at the user's request: " + "; ".join(
            "%s (%d commits, %d PRs)" % (label(v, w), v["commits"], v["prs"])
            for w, v in sorted(left_out, key=lambda kv: -kv[1]["commits"])) + ".", ""]
    out += ["## Lines changed", "",
            "Raw `git --numstat`, merges excluded, binaries counted as zero.", "",
            "| Developer | Added | Removed | Net | File changes |",
            "| --- | ---: | ---: | ---: | ---: |"]
    for who, v in sorted(humans.items(), key=lambda kv: -(kv[1]["added"] + kv[1]["removed"])):
        out += [f"| {label(v, who)} | {fmt_loc(v['added'])} | {fmt_loc(v['removed'])} | "
                f"{v['added'] - v['removed']:+,} | {v['files']:,} |"]
    out += [f"| **Total (humans)** | **{fmt_loc(sum(v['added'] for v in humans.values()))}** | "
            f"**{fmt_loc(sum(v['removed'] for v in humans.values()))}** | "
            f"**{sum(v['added'] - v['removed'] for v in humans.values()):+,}** | |", ""]
    out += ["## Activity per repository", "",
            "| Repo | Commits | Merged PRs | Lines added | Lines removed | Contributors |",
            "| --- | ---: | ---: | ---: | ---: | ---: |"]
    for repo, stat in sorted(repo_stats.items(), key=lambda kv: -kv[1]["commits"]):
        out += [f"| {repo} | {stat['commits']} | {stat['prs']} | {stat['added']:,} | "
                f"{stat['removed']:,} | {len(stat['contributors'])} |"]
    out += ["", "## Repo concentration", "",
            "| Repo | Human commits | Contributors | Largest share |",
            "| --- | ---: | ---: | --- |"]
    dropped = False
    entries = []
    for repo, stat in repo_stats.items():
        shares = {who: n for who, n in stat["contributors"].items() if who not in excluded}
        dropped = dropped or len(shares) != len(stat["contributors"])
        total = sum(shares.values())
        if not total:
            if shares or stat["contributors"]:
                entries.append((0, f"| {repo} | 0 | 0 | _(no remaining contributor)_ |"))
            continue
        top = max(shares.items(), key=lambda kv: kv[1])
        entries.append((total, f"| {repo} | {total} | {len(shares)} | "
                               f"{label(people.get(top[0], {}), top[0])} "
                               f"{100.0 * top[1] / total:.0f} % |"))
    # Sorted on the same figure the table prints, so a filtered repo cannot
    # outrank one with more remaining commits.
    out += [line for _, line in sorted(entries, key=lambda entry: -entry[0])]
    if dropped:
        out += ["", "_Commits, contributor counts and shares here exclude the developer(s) "
                "removed at the user's request._"]
    out += ["", "## Analysis & recommendations", "",
            "_(the agent fills this in from the figures above and the mined views below)_", ""]
    return out


def render_deep(args, ctx):
    repos = [r for r in sorted(ctx["repos"], key=lambda r: -ctx["repos"][r]["commits"])
             if ctx["repos"][r]["commits"]][: args.mine_top]
    if not repos:
        return []
    tool, dbroot = ctx["tool"], args.dbdir or os.path.join(args.out + ".dbs")
    os.makedirs(dbroot, exist_ok=True)
    out = ["## Mined views", "",
           f"`mine` on the {len(repos)} busiest repos. Tests are excluded from hotspots; "
           "the count of excluded test files is reported per repo.", ""]
    for repo in repos:
        path = os.path.join(args.root, repo)
        db = os.path.join(dbroot, repo + ".sqlite")
        try:
            tool.ensure_engines(path)
            warnings = tool.mine(path, args.since, args.until, db)
        except RuntimeError as exc:
            out += [f"### {repo}", "", f"_mine failed: {exc}_", ""]
            continue
        hotspots = tool.view(db, "hotspots", 3000).get("hotspots", [])
        prod = [h for h in hotspots if not TEST_RE.search(h["path"])]
        coupling = tool.view(db, "coupling", 8).get("coupling", [])
        bus = tool.view(db, "bus-factor").get("bus-factor", [])
        out += [f"### {repo}", ""]
        if bus:
            row = bus[0]
            out += [f"**Bus factor {row['bus_factor']}** over {row['authors']} authors, "
                    f"{row['total_commits']} commits mined.", ""]
        if hotspots:
            shown = prod[:6]
            if shown:
                out += ["| Hotspot file | Commits | Complexity |", "| --- | ---: | ---: |"]
                out += [f"| `{h['path']}` | {h['commits']} | {h['complexity']} |" for h in shown]
            else:
                out += [f"_No production hotspots: all {len(hotspots)} are tests._"]
            notes = []
            if len(prod) > len(shown):
                notes.append("%d further production hotspot file(s) not shown."
                             % (len(prod) - len(shown)))
            tests = len(hotspots) - len(prod)
            if tests:
                notes.append("%d hotspot file(s) are tests and were excluded." % tests)
            if notes:
                out += [""] + notes
        else:
            out += ["_No hotspots: the mine extracted no code units._"]
        for warning in warnings[:3]:
            out += ["", f"`{warning}`"]
        if coupling:
            out += ["", "| Coupled pair | Shared commits |", "| --- | ---: |"]
            out += [f"| `{c['path_a']}` ↔ `{c['path_b']}` | {c['shared_commits']} |"
                    for c in coupling[:5]]
        out += [""]
    return out


def main(argv):
    parser = argparse.ArgumentParser(add_help=True)
    parser.add_argument("--repos", required=True, help="comma-separated repo directory names")
    parser.add_argument("--root", required=True, help="directory holding the checkouts")
    parser.add_argument("--since", required=True)
    parser.add_argument("--until", required=True)
    parser.add_argument("--out", required=True, help="report file (.md)")
    parser.add_argument("--mine-top", type=int, default=3)
    parser.add_argument("--no-mine", action="store_true")
    parser.add_argument("--identities", help="identity fold JSON")
    parser.add_argument("--exclude",
                        help="comma-separated names, addresses or logins to leave out")
    parser.add_argument("--dbdir", help="where the mine stores go (default: <out>.dbs)")
    parser.add_argument("--forensics", default=os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "tools", "forensics.sh"))
    args = parser.parse_args(argv)

    # `.forensics/` only exists after a run or mine, so the documented
    # `--out <repo>/.forensics/team.md` would otherwise traceback on a fresh repo.
    for path in (args.out, args.out + ".identities.json"):
        try:
            os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
        except OSError as exc:
            return fail("cannot create %s: %s" % (os.path.dirname(path), exc))

    try:
        result = build(args)
    except RuntimeError as exc:
        return fail(str(exc))
    if result is None:
        return 1
    people, ctx = result

    if not args.identities:
        draft = suggest(people)
        draft["_hint"] = ("Name each person, move every alias into them, list "
                          "automated service accounts under _automation, then "
                          "re-run with --identities <this file>.")
        draft["_observed"] = {"emails": sorted(ctx["seen"]["emails"]),
                              "logins": sorted(ctx["seen"]["logins"])}
        path = args.out + ".identities.json"
        try:
            with open(path, "w") as handle:
                json.dump(draft, handle, indent=1)
        except OSError as exc:
            return fail("cannot write %s: %s" % (path, exc))
        print("STOP: no --identities. Wrote a draft fold to " + path)
        print("Review it (one entry per person), then re-run with --identities " + path)
        return 0

    body = render(args, people, ctx)
    if not args.no_mine:
        body += render_deep(args, ctx)
    body += ["## Method", "",
             "- Commit counts come from `forensics commits`, which selects on **author** "
             "date; line churn (`git --numstat`) and the mined views select on **committer** "
             "date. The two bases diverge on rebased or backdated commits, so a commit can "
             "appear in one and not the other. Every figure is a volume measure, not a "
             "productivity ranking.",
             "- Automation identities are excluded from the human table and listed in full.",
             "- Identity folding is applied from the `--identities` file only. Unfolded "
             "aliases (one person under several emails or logins) appear as separate rows.",
             ""]
    try:
        with open(args.out, "w") as handle:
            handle.write("\n".join(body) + "\n")
    except OSError as exc:
        return fail("cannot write %s: %s" % (args.out, exc))
    print("wrote " + args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
