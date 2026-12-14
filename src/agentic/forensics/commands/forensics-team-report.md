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

Match repos to tracked projects by directory name. Then mark the **auto-deploying GitOps repos**
as out of scope before presenting anything: a repo whose commit to the default branch deploys by
machine is deployment plumbing, not product or library code.

Exclude a repo only on configuration that shows its default branch deployments happen by themselves:
an Argo CD `Application`/`ApplicationSet` with `syncPolicy.automated` targeting this repo, a Flux
`Kustomization` reconciling this repo with apply on, or a workflow triggered by a push to the
default branch whose job deploys. A manual-sync Application, a Flux `GitRepository` alone or a
standalone manifest is not evidence — each can sit unused, or point at another repo. Decide from
file contents, not names: list the paths with
`gh api repos/<owner>/<repo>/git/trees/<default>?recursive=1` — `<default>` is
`gh api repos/<owner>/<repo> --jq .default_branch` — then read the candidates with
`gh api -H 'Accept: application/vnd.github.raw' repos/<owner>/<repo>/contents/<path>?ref=<default>`.
A directory such as `argocd/`, `apps/` or a kustomize/helm tree is only a place to look, never the
evidence; it is the manifest or workflow content that confirms the exclusion. Infrastructure and
observability repos (charts, dashboards, tooling) stay in — only an automatic deployment on push
puts a repo out.

Never ask whether to exclude them; exclude them and say so. Present **one table** — repo, last
push, tracked or not, status (`in scope` or `excluded — deploys on push`). The default selection is
every non-archived, non-fork in-scope repo; the excluded ones stay out of it, and the user has to
name one to bring it in. Then ask which to include. Never proceed on a repo set the user has not
named. A repo the user names explicitly is included even when the default dropped it.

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

Give the file path, the figures that justified each conclusion, the repos that were cloned or
skipped, naming the GitOps repos excluded by default. Change nothing in version control.

## Notes

- `$DEV_BOT_ROOT` is exported by the harness. If it is unset, fall back to the paths inside the
  dev-bot checkout.
