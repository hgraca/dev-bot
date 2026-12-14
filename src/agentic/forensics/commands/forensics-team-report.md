---
name: devbot:forensics-team-report
description: Build a cross-repo developer-activity report over a chosen set of repos and time window — clone and register any the user picks that devbot does not track yet
---

Build a portfolio report: who changed what, across several repositories, in one window.

`$ARGUMENTS` optionally names the GitHub org or user to list repos from. When it is empty, take
the owner from the current project's `origin` remote.

## 1. Ask which repositories

List what is on offer and what devbot already knows about:

```bash
gh repo list <owner> --limit 200 --json name,isArchived,isFork,updatedAt
devbot tool list-projects --json
```

Match repos to tracked projects by directory name, then present **one table** — repo, last push,
tracked or not — and ask which to include. Offer every non-archived, non-fork repo as the default,
and never proceed on a repo set the user has not named.

Ask one more question before the run starts, in the same round:

> Do you have any other adjustments — for example, exclude certain contributors?

An answer naming people, addresses or logins is honoured by the collector's `--exclude` (step 5).
It removes them from every per-developer table, from the Headline's automation remainder, and from
the Repo-concentration totals and shares; their commits still count as repository activity in the
per-repository figures. An answer of none is a normal answer — do not invent an exclusion, and do not
ask again later.

## 2. Clone and register the untracked ones they chose

Clone into the workspace root — the parent directory the tracked projects share. Register the path in
the `projects` array of `.devbot.global.jsonc` — the file `devbot tool list-projects` reads, found at
`$DEV_BOT_ROOT/.devbot.global.jsonc` — through its sanctioned writer, never a hand edit:

```bash
python3 "$DEV_BOT_ROOT/src/_shared/add_project.py" "$DEV_BOT_ROOT/.devbot.global.jsonc" <path>
```

It is idempotent, locks the file and moves the result into place atomically, which a hand edit cannot.
Then run `devbot init <path>`. Reconcile never rewrites a key present in both configs, so the entry
survives `devbot update`.

In a polyrepo that reaches its children through a symlink farm (the project's memory names it), add
the link there too — and keep it a symlink, as that farm requires.

Say which repos you added. Never clone into a path the user did not agree to.

## 3. Ask for the time window

Never guess it. Bounds are `YYYY-MM-DD` in **UTC**; offer the last calendar quarter as the default.

## 4. Settle the identity fold

Run the collector once **without** `--identities`. It stops, writes `<out>.identities.json` with a
first-draft fold and exits — no report is produced. Show that draft to the user: one entry per
person, every alias email and login moved into them, and service accounts listed under
`_automation`. Identities the draft could not join (a login sharing no token with its email) are the
questions to ask them.

```
python3 "$DEV_BOT_ROOT/src/agentic/forensics/lib/team_report.py" \
  --repos <a,b,c> --root <workspace-root> --since <date> --until <date> --out <file.md>
```

## 5. Generate the report

Re-run the same command with `--identities <out>.identities.json`. It writes the report plus the
mined views (`--mine-top N`, default 3, `--no-mine` to skip); missing language engines are
provisioned per project before mining.

Add `--exclude <alias,...>` for anyone the user chose to leave out — a canonical name, an address or a
login each resolve to the same person, and they move from the human tables to an _Excluded_ line.

## 6. Fill in `## Analysis & recommendations`

Load the `devbot:forensics` skill and fill the section per its **Turning figures into
recommendations** — it owns what each view means and how a figure becomes a recommendation.

## 7. Report back

Give the file path, the figures that justified each conclusion, and the repos that were cloned or
skipped. Change nothing in version control.

## Notes

- `$DEV_BOT_ROOT` is exported by the harness. If it is unset, fall back to the paths inside the
  dev-bot checkout.
