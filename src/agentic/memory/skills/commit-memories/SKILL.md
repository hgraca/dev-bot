---
name: devbot:commit-memories
description: "Use at wrap-up to publish the session's captured memories and global lessons. Triggers on 'commit the memories', 'publish the session memories'."
---

# Commit Memories and Lessons Learned

The finish flow's memory capture writes notes into one or more projects' vaults. This skill turns those
writes into reviewable commits: a branch and a pull request in the repository that owns each note, so a
memory is never stranded on a local default branch and a cross-project lesson is never left untracked in
the toolkit.

Three rules make it safe rather than noisy:

- **The project the note belongs to owns the pull request.** A project-vault note goes to that
  project's repository under the vault title; a global lesson goes to the dev-bot repository under the
  global-memories title, where the shared store lives. One standing pull request per stream and
  repository.
- **Unattended.** The finish flow asks nothing: commit, push and open or update the standing pull
  request directly. The pull request's review is where a note is accepted, edited or dropped.
- **One standing pull request per stream.** Every capture's vault notes go to the same vault pull
  request, and its global lessons to the same global-memories pull request; a second one splits the
  review and the history of what the agents learned.

## When to Apply

- `devbot:remember-session` step 4, after the capture has written its notes.
- The user asks to commit or publish the session's memories.

## Preconditions

- `gh` is installed and authenticated (`gh auth status`). If it is not, stop and report it — never guess at credentials.
- The repository's `origin` is reachable and pushable. A repository that fails either test is skipped and reported, not forced.

## Procedure

### 1. Collect the capture's files and group them by repository and stream

Take the files the capture created or modified — never the whole vault. Resolve each to the repository
that owns it and the stream it belongs to:

| File written under                                           | Stream | Owning repository         | Standing title                                                       |
| ------------------------------------------------------------ | ------ | ------------------------- | -------------------------------------------------------------------- |
| `<project>/<devbot_dir>/memory/...`                          | vault  | that project's repository | `chore(agents): commit memories and lessons learned`                 |
| `latent/global/<tech>/...` (a symlink into the global store) | global | the dev-bot repository    | `chore(global-memories): commit global memories and lessons learned` |
| `$DEV_BOT_ROOT/storage/global-memories/<tech>/...`           | global | the dev-bot repository    | `chore(global-memories): commit global memories and lessons learned` |

The residue sweep in step 3 adds every note an earlier session left unpublished.

Group by **repository and stream**: one repository can carry both a vault pull request and a
global-memories pull request — never mix the two in one branch or pull request.

A global note may be named by its project-vault path —
`.agents/memory/latent/global/<tech>/note.md` — which is a symlink. Resolve it physically
(`cd "$(dirname <path>)" && pwd -P`) and use its dev-bot-relative target
(`storage/global-memories/<tech>/note.md`) for every later check, copy and stage; never use the
symlink path.

Resolve the repository root with `git -C <dir> rev-parse --show-toplevel`. A global note resolving
into the dev-bot checkout is expected, not an error; an answer that matches neither the note's owning
project's checkout nor the dev-bot checkout means the note is somewhere else — report it, do not
commit through a symlink. In a polyrepo session, resolve each project-vault note with
`devbot tool project-for-path <file>` and use the owner's own `devbot_dir` and repository; never the
polyrepo root.

A directory that is not a git repository is skipped with a **notice** line in the owning project's
`.agents/logs/memory-index.log` — no warning, no failure.

### 2. Apply the tracking gate

- **Project-vault notes** are published only when the owning project's effective `commit_memory` is
  `true` (`devbot tool project-for-path <file> --key commit_memory` — project-first, global-fallback;
  absent everywhere means `false`) **and** `git -C <root> check-ignore <path>` reports the file is not
  ignored. That probe exits 0 when the path **is** ignored (skip it), 1 when it is not (publish it),
  and 128 on error — a 128 is a stop-and-report, never a publish. A blanket `.gitignore` can shadow
  the surgical excludes even with `commit_memory: true`; check the file itself. A skipped file stays
  local: there is nothing to fix and nothing to ask.
- **Global-store notes** are always published: the dev-bot repository tracks
  `storage/global-memories/` by design, whatever a project's `commit_memory` says.
- Drop a group only once step 3's sweep has run: a group the capture wrote nothing for can still
  receive an orphan, and one that is empty after both is dropped then.

### 3. Find the standing pull request for each group

Run `gh` from that repository's root (or pass `--repo <owner/name>`), with the default branch read from
`gh repo view --json defaultBranchRef --jq .defaultBranchRef.name`. Fetch the base explicitly — an
installed toolkit is a shallow, tag-only clone, where the configured refspec never creates
`refs/remotes/origin/<default>`:

```bash
git -C "$root" fetch origin "+refs/heads/$default:refs/remotes/origin/$default"
# a shallow clone fetches the same ref at depth 1, so it stays small:
git -C "$root" fetch --depth 1 origin "+refs/heads/$default:refs/remotes/origin/$default"
```

Use the `--depth 1` form only when `git -C "$root" rev-parse --is-shallow-repository` prints `true`.
A plain `git fetch origin` is not enough. When the fetch fails or the ref still does not resolve,
report the repository and skip it — never fall back to the local default.

```bash
# vault group
gh pr list --state open --limit 200 --json number,url,headRefName,title \
  --jq '.[] | select(.title == "chore(agents): commit memories and lessons learned")'

# global group
gh pr list --state open --limit 200 --json number,url,headRefName,title \
  --jq '.[] | select(.title == "chore(global-memories): commit global memories and lessons learned")'
```

Match the group's title exactly in `--jq`, never through `--search`. Set the limit: the default page
is 30, and a standing pull request beyond it would read as "none".

- **None** — a new branch and a new pull request.
- **One** — append to it: use its `headRefName` and open no second pull request.
- **More than one** — do not guess and do not open a third: report the collision in the wrap-up report
  and skip that group. The finish flow does not wait for an answer.
- **Neither `origin/<default>` nor `origin/<headRefName>` resolves after the explicit fetch** — report
  the group and skip it; never revive or guess a base.

**Drain the residue.** A session that died before publishing leaves its notes dirty in the checkout,
and this capture's file list does not include them — nothing else would ever carry them. Sweep **every
owner repository the wrap-up touches, even one the capture wrote nothing for**: a session that only
noticed an earlier session's dirty note would otherwise leave it stranded. With the base fetched above:

```bash
devbot tool memory-residue --cwd "$root" --json
```

The payload is `{"orphans": [{"path", "state", "stream"}], "pending": [{"path", "pr", "stream"}],
"landed": [{"path", "state", "stream"}], "unknown": [{"path", "state", "stream"}], "degraded": [str]}`.
An **orphan** is a path every ref was read for and none holds — neither the default branch nor an open
memories pull request — so it is unpublished work, and this run carries it exactly like a captured note;
a `renamed` one is carried as its new path, a `copied` one as the new path only, and a `deleted` one as
the removal step 5 stages. A **pending** path is already on an open memories pull request, and a
**landed** one is on the default branch: report those in the wrap-up and never republish them. An
**unknown** path is the one case that is neither: a base ref that could not be fetched, a default branch
that could not be read, a `gh` listing that failed or came back full, or a memories branch that could not
be fetched leaves the question open, so the tool proves nothing and this run publishes none of it.
Report an `unknown` set and the `degraded` reasons, and publish only the capture's own files — the next
sweep, on a checkout whose refs resolve, will settle them.

Two rules keep an orphan in its own place. **Its stream decides its group** — an entry tagged `global`
joins the global-memories group, one tagged `vault` the owning project's vault group, never the other
way round. **Step 2's gates apply to it unchanged** — a swept path whose owner has
`commit_memory: false`, or that `git check-ignore` skips, stays local like a captured file and is
reported, never force-added.

In a polyrepo session this is each owner (`--cwd <owner>`): a note is published in the repository that
owns it, never in the polyrepo root, and discovery reads one page of 200 open pull requests — a listing
that comes back full is `unknown` rather than a reason to publish.

Lookup and create are not atomic: two wrap-ups can both see "none". Step 6's `gh-pr-open --type` re-lists
the group's title after creating one and reports a twin in its `twins` field; report both URLs and
leave both open — never close another session's pull request. The rule is "append when you see one";
a twin created concurrently belongs to the human.

### 4. Prepare the branch

Everything runs from the repository's main checkout; never switch its checked-out branch.

- **Standing pull request found** — fetch the branch into its remote-tracking ref:
  `git -C "$root" fetch origin "+refs/heads/<headRefName>:refs/remotes/origin/<headRefName>"` (add
  `--depth 1` in a shallow clone). Then cut a **fresh** temporary worktree from
  `origin/<headRefName>`, detached. Never reuse another session's worktree: it may hold dirty or
  staged changes, or a `HEAD` that differs from the fetched tip.
- **No standing pull request** — the default fetch from step 3 already ran; create a branch from
  `origin/<default>`, named for the stream: `chore/commit-memories-<YYYYMMDD-HHMMSS>-<pid>` for a
  vault group, `chore/global-memories-<YYYYMMDD-HHMMSS>-<pid>` for a global group. `<pid>` is the
  shell's `$$`, so two finish flows in the same second cannot collide; a merged or closed branch is
  never revived. If the branch still exists, retry with a fresh nonce.

A failed run's temporary worktree may be reaped while git keeps its registration — `/tmp` is reaped,
the entry is not. Run `git -C "$root" worktree prune` before creating a new one, and never reuse a
vanished path.

Use a temporary linked worktree, not the main checkout:

```bash
wt="$(mktemp -d)/wt"
git -C "$root" worktree add -b "$branch" "$wt" "origin/$default"  # new branch
git -C "$root" worktree add --detach "$wt" "origin/$branch"       # standing branch
```

A detached worktree needs no branch checkout, so a concurrent session's worktree cannot block it and
the commit is pushed to `HEAD:<headRefName>`. The temporary worktree keeps the main checkout
untouched and needs no ignore rule; remove it after the push. Never reuse another session's
worktree — a fresh detached one is safe beside it.

### 5. Commit the notes

Before copying anything, run `git -C "$wt" check-ignore <path>` for each destination path — the probe
works on a path that does not exist yet, and the branch's `.gitignore` decides. A **project-vault**
path that is ignored is skipped. A **global-store** path that is ignored is a defect: the store is
tracked by design, so report it as an error and leave the file out — never drop it silently and never
force-add it. Copy the accepted paths from their main-checkout location to the group's
repository-relative path — a global note uses its `storage/global-memories/...` target resolved in
step 1 — creating directories as needed. A path that is **absent** from the checkout is a removal, not
a copy: `git -C "$wt" rm -- <path>`, and skip it when the branch does not carry the path either. A copy
is never blind: when the standing branch already
carries the path, compare before writing — identical content is a no-op, and different content is an
earlier capture's published but unmerged edit, which is reported as a conflict for the human to
resolve on the pull request and **never overwritten**. Step 7 leaves the checkout on `HEAD`, so a
blind copy would publish `HEAD` plus this capture's edit and silently drop the earlier one. Then, in
the worktree:

- run the commit protocol's checks over the copied files — `devbot:format-md` for every Markdown note,
  plus the project's lint and tests when they cover the vault;
- stage the exact paths (`git -C "$wt" add -- <paths>`), never a blanket add;
- commit one atomic memory commit with a Conventional Commit (`devbot:git-commits`), for example
  `docs(memory): capture session memories and lessons`.

Nothing staged means nothing to publish: skip the group. Memory commits are ordinary commits,
never fixups: a capture writes new notes, so even a correction to an earlier note is a new ordinary
commit, and the append path's earlier memory commits are never rewritten.

### 6. Publish

Publishing is one call — `gh-pr-open --type <stream>` (`devbot-tools gh-pr-open` through MCP, `devbot tool
gh-pr-open` on the CLI) — naming the worktree it publishes from:

```bash
devbot tool gh-pr-open --type proj-memories --cwd "$wt" --branch "$branch"     # vault group
devbot tool gh-pr-open --type global-memories --cwd "$wt" --branch "$branch"   # global group
```

`--cwd` is not optional on a typed call: the tool resolves the branch, the remote and the head from
the checkout it is given, so a call that names none is refused rather than acting on whatever
directory the harness happened to run it in.

`--branch` names the branch these commits are published as. Pass it always: step 4's standing-branch
worktree is **detached**, where the tool cannot read a branch name and refuses a call without it, and
on the new branch's attached worktree it matches `HEAD`, so the call is identical either way.

- `proj-memories` opens against the repository the `origin` remote points at — the owning project's.
- `global-memories` opens against the dev-bot repository, resolved from the tool's own location
  (`DEV_BOT_ROOT` when set); a dev-bot checkout it cannot find is refused, so a global lesson cannot
  land in a project.
- `--remote <name>` pushes somewhere other than `origin`. `--repo <owner/name>` overrides the
  repository, and the remote must match it or the call is refused.

The call prints the URL, `"pr": "opened"` or `"appended"`, `"body"`, `"twins"` and what the push did.
It never requests a review: the pull request's review is the human's. Two outcomes belong in the
report:

- **`"body": "unchanged"`** — an append leaves the standing pull request's body as it is, so a
  `--body-file` passed there was not applied.
- **`"twins"` not empty** — a second standing pull request appeared between the look-up and the
  creation, i.e. another session finished at the same moment.

The titles are fixed because they are the standing home for this kind of change, not a summary of the
notes — `chore(agents): commit memories and lessons learned` for a vault group and
`chore(global-memories): commit global memories and lessons learned` for a global group — and the
bodies are the ordinary Problems/Solutions shape the tool carries. The title, repository and body are
fixed per stream by the tool, so a session never composes one; pass `--body-file` only to say
something the standing body does not.

A push that fails leaves the commit in the worktree — on the local branch when the skill created one,
otherwise in the detached `HEAD`. Keep the worktree and make a detached commit reachable by naming it:
`git -C "$wt" branch chore/commit-memories-recovered-<timestamp> HEAD`. The main checkout's copy stays
where it is as well, since step 7 — which returns it to `HEAD` — does not run. Report that branch, the
worktree and the failure, and open no pull request. Never merge, never push the default branch, never
force-push, and never request a review — the pull request's review is the human's.

### 7. Clean up and report

**Remove the copies of the notes this capture added**, for the paths it published and only for
those. A published note whose copy stays behind is duplicate state: untracked or
staged in a checkout that is usually on the default branch, it is one absent-minded `git add -A` away
from a memory commit on `main`, and it reads in every later `git status` as work still pending. Do this
**only for a group the remote now holds** — a `push` value of `"pushed"`, or `"already up to date"` when
the remote already carried the commits. A failed push raises before this step: it keeps the worktree,
leaves the checkout's copy untouched, and the commit never reached the remote. `published` is the
group's accepted paths, repository-relative — step 5's targets, so a global note is its
`storage/global-memories/...` path, never the `latent/global/` symlink spelling:

The clearing is the destructive act, so it runs under the install-level wrap-up lock and clears nothing
without it — a lock it cannot take keeps every copy, still removes the worktree below, and reports the
group as not cleaned. It re-checks both stores before touching a path, because the capture's own writes
are editor operations no lock can cover:

```bash
# shellcheck source=/dev/null
source "${DEV_BOT_ROOT}/src/_shared/functions.sh"
restore_failed=0                             # per group: one group's failure is not another's
if _devbot_lock_wait "${DEV_BOT_ROOT}/storage/run/vault-cleanup.lock" 30 \
  "another wrap-up is clearing the vault — serialising"; then
  for path in "${published[@]}"; do          # the capture's own paths, repository-relative
    # both working copies: absent twice is a published deletion, not a mismatch
    if [ -L "$root/$path" ]; then
      echo "kept $path — the checkout holds a symlink, not the note"; continue
    fi
    if [ -e "$root/$path" ]; then
      cmp -s "$root/$path" "$wt/$path" || { echo "kept $path — changed since it was published"; continue; }
      # the executable bit is a change too: checkout would reset it silently
      [ "$([ -x "$root/$path" ] && echo x || echo -)" = "$([ -x "$wt/$path" ] && echo x || echo -)" ] \
        || { echo "kept $path — the executable bit changed since it was published"; continue; }
    elif [ -e "$wt/$path" ] || [ -L "$wt/$path" ]; then
      echo "kept $path — the checkout lost a note the publish still carries"; continue
    fi
    # only a staged change is compared: an unstaged index entry is just HEAD. The
    # mode is part of the entry, so a staged chmod is not read as "same content".
    if ! git -C "$root" diff --cached --quiet -- "$path" 2>/dev/null; then
      staged=$(git -C "$root" ls-files -s -- "$path" 2>/dev/null | awk '{print $1, $2}')
      published_entry=$(git -C "$wt" ls-files -s -- "$path" 2>/dev/null | awk '{print $1, $2}')
      [ "$staged" = "$published_entry" ] || { echo "kept $path — a staged entry differs from the published one"; continue; }
    fi
    # end exactly where HEAD is: a tracked note returns to its committed copy, a new one goes
    if git -C "$root" cat-file -e "HEAD:$path" 2>/dev/null; then
      git -C "$root" checkout HEAD -- "$path" \
        || { echo "WARN: could not restore $path"; restore_failed=1; }
    else
      # --ignore-unmatch: an untracked note has no index entry, and that is not a failure
      git -C "$root" rm --cached --quiet --ignore-unmatch -- "$path" 2>/dev/null \
        || { echo "WARN: could not unstage $path"; restore_failed=1; }
      rm -f -- "$root/$path" || { echo "WARN: could not remove $path"; restore_failed=1; }
    fi
  done
  if [ "${restore_failed:-0}" -ne 0 ]; then
    echo "WARN: a restore failed — keeping the worktree and its branch"
  else
    exec 200>&-                               # release before the worktree removal below
  fi
else
  echo "WARN: copies kept — the wrap-up lock is unavailable"
fi
```

Deleting the file is not enough when the note was staged — the index keeps the entry and `git status`
reports a deletion waiting to be committed, which is the same residue in a new shape. That is why the
unstage carries `--ignore-unmatch`: an untracked note has no index entry, and its absence is the normal
case rather than a failure. A genuine unstage error is reported and sets the same flag the worktree
removal reads.

**Only now remove the temporary worktree**, and only when every restore succeeded. The order matters
in both directions: the comparison reads the published copy out of `$wt`, so removing the worktree
first turns every note into "changed since it was published" and none is ever removed; and a failed
restore leaves its note dirty, so `$wt` is the last copy of what was published and stays until the
human looks.

```bash
if [ "${restore_failed:-0}" -eq 0 ]; then
  git -C "$root" worktree remove "$wt"
else
  echo "kept $wt — a restore failed, so the published copy stays recoverable here"
fi
```

A worktree that was already there belongs to its session — leave it.

**A group that had nothing to publish still runs this cleanup.** A run interrupted between the push and
this step leaves a note the rerun finds already on the branch: it stages nothing, reports the group as
skipped, and would leave the residue this rule exists to remove. `published` is the group's accepted
paths whether or not staging found anything new, so the loop above runs for that group too — the skip
applies to the commit, not to the cleanup.

A new note is deleted rather than kept as a spare: its content is on the branch, and the branch is where
a memory lives until it merges. The cost is visibility — `search-memories` indexes the vault tree, so
until that pull request merges the note answers no query and the next capture's dedup check cannot see
it. Check the standing pull request's diff before capturing the same lesson again. The removal is
conditional on the file still holding the published content, because the checkout is shared: a session
that edited the note after this capture wrote it has a real edit there, and deleting or reverting it
would destroy work the capture cannot see. That guard covers edits made between the capture and this
step, which is the realistic window — it cannot cover a write landing in the instant between the
comparison and the removal, a race no shell guard wins and no lock here arbitrates. Anything caught in
it is recoverable, because the published copy is on the branch: `git show <remote>/<branch>:<path>`. A
**tracked** note that still holds exactly what was published is restored to `HEAD` for the same reason a
new note is deleted: its edit is on the branch, and a checkout left dirty is the residue this step
exists to remove — it reads as work still pending, and an absent-minded `git add -A` publishes it a
second time. The comparison above is what keeps that safe: a tracked note another session edited after
this capture keeps its edit and is reported, and step 5's conflict rule keeps an earlier capture's
published edit from being overwritten in the first place. The lock serialises two wrap-ups clearing the same checkout — a shell call's lock dies with that
process, so it covers this step and not the capture that wrote the notes. Those writes are editor
operations no lock can reach, and the checks above are what protect them: the working copy must equal
what was published — its content and its executable bit — and a staged entry, mode included, must match
the published one. A path that fails either check is kept and
reported, never reasoned about.

The checkout ends **exactly where `HEAD` is** — a tracked note returns to its committed copy, a new note
disappears. A published _deletion_ is the same rule: the note comes back locally until the pull request
merges, which is the state a clean checkout of `main` should be in. No worktree file offers an atomic compare-and-swap, so an edit landing
inside the instant between a comparison and the write is not caught; when it was the published content,
`git show <remote>/<branch>:<path>` recovers it. A path neither the capture nor the residue sweep published is never touched, however dirty the checkout
looks: another session's files are its own to publish, and a capture that deletes them destroys work it
cannot see. A swept orphan is the exception, and only because this run published it: its copy is
cleared exactly like a captured note's.

Report one line per group: the pull request URL, or why the group was skipped. Say when nothing was
published: an unchanged vault is a valid outcome.

Count each published pull request's commits (`gh pr view <url> --json commits --jq '.commits |
length'`). When the count is **greater than 10**, report the number and recommend merging the pull
request: it is overdue for review, and another append only grows it.

## MUST

- Group by the repository and stream that owns each note: project vault → that project; global
  store → dev-bot. Never mix the two streams in one branch or pull request.
- Keep one standing pull request per group, titled exactly the stream's title:
  `chore(agents): commit memories and lessons learned` for a vault group and
  `chore(global-memories): commit global memories and lessons learned` for a global group; append to
  the open one instead of opening a second.
- Publish unattended from the finish flow: no permission prompt, no confirmation round.
- Publish with `devbot-tools gh-pr-open --type proj-memories|global-memories` — the tool owns the push,
  the creation and the append; never compose the title or open the pull request by hand.
- Commit only the capture's memory files, staged explicitly, on a branch — never the default branch.
- **Drain the residue on every run** — a `memory-residue` orphan is published with the capture's files;
  a `pending`, `landed` or `unknown` path is reported and never republished.
- **Clear only the copies this capture published, once the remote holds them** — a new note is deleted
  and a tracked note is restored to `HEAD`, each only while the checkout copy is still exactly the
  published content; a copy another session has since edited keeps its edit and is reported, and a path
  neither the capture nor the residue sweep published is never touched.
- Respect `commit_memory` and `git check-ignore` for project-vault notes; the global store needs no
  such gate.
- Report every pull request URL, and every group skipped or left with an unpushed branch.
- Report a standing pull request that carries more than 10 commits, and recommend merging it.

## MUST NOT

- Merge a pull request, force-push, push the default branch, or open a second standing pull request.
  The memory branch is only ever appended to, so the `git-force-push` tool has no place in this flow.
- Commit through a symlink, or treat a global note as project-vault content.
- Stage the whole vault, work folders, `thinking/`, or any file neither the capture nor the residue
  sweep named.
- Write memory notes: the capture is the only writer, and this skill runs after it.
- Ask a question during the finish flow when the state is ambiguous — report it and stop that
  repository.
