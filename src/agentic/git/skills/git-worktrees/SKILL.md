---
name: devbot:git-worktrees
description: "Under the `worktrees` workflow (the default) or `branch-fallback-worktrees`: use when you are about to make changes you will commit and are not already inside a linked git worktree — before editing, isolate the work in a worktree under <devbot_dir>/worktrees/, or under `branch-fallback-worktrees` start the task branch in the main checkout when it is free."
---

# Git Worktrees

Under the `worktrees` workflow every commit is made from a **linked worktree**, never from the main
checkout. The finish flow's memory publishing is no exception to the branch rule: `devbot:commit-memories`
copies the capture's vault notes into a temporary linked worktree, commits them on a memory branch, and
opens or appends that branch's standing pull request. This keeps the
main checkout's checked-out branch untouched, and gives each task an isolated branch cut from the
**remote** default branch. This is the `worktrees` workflow, the default; a project selects
another workflow with the `workflow` key (see [Opting out](#opting-out)). Under
`branch-fallback-worktrees` a worktree is the exception: see
[Branch-fallback-worktrees](#branch-fallback-worktrees).

## Before editing (MUST)

### No silent exceptions

A worktree commit is inert for the running session when the changed files are harness-consumed
tooling: skills, commands, MCP launchers/config, hooks — everything the harness reads through
symlinks into the main checkout. If you believe a worktree commit will not take effect, **stop and
ask** — do not silently work in the main checkout. The two sanctioned options are:

- **(a) worktree commit** — the change takes effect after merge or checkout; say so in the hand-back.
- **(b) main-checkout commit, user-approved** — only with the user's explicit go-ahead: work on the
  **current branch** (never the default branch unless explicitly requested by the user), stage only
  your files and commit with a pathspec, and never push.

State the chosen option in the hand-back so the trade-off stays visible.

### Polyrepo sessions

In a polyrepo project, resolve the owning project of the files in play first — a
polyrepo is a container for sibling repositories, not a codebase, so `create` refuses it even
when it has commits. Carry the owner through every command in this skill with one variable; the
worktree then lands under the **owner's** `<devbot_dir>/worktrees/` and the owner's `workflow`
setting decides whether it applies:

```bash
project=(--project "$(devbot tool where <file> | jq -r .path)")
```

In a normal project the variable stays empty and the commands run as written:

```bash
project=()
```

Every subcommand that needs a repository takes that array — `checkout-state`, `start`, `resume`, `create`,
`enabled`, `list`, `path`, `push` and `remove` — so a polyrepo session acts on a child while running from its own root.
`create`, `enabled`, `checkout-state`, `start` and `resume` refuse the polyrepo root itself; the rest would silently resolve the
polyrepo's repository, so always carry `--project`. `<branch>` is the branch name, never the
worktree directory name. Running the tool with the child's main checkout as the working directory
works too, but `--project` does not depend on the shell's location.

Then check the workflow in use — exit `0` with `true` means the `worktrees` workflow applies; exit
`0` with `fallback` means `branch-fallback-worktrees` — follow
[Branch-fallback-worktrees](#branch-fallback-worktrees) first; exit `1` means the
project selected another workflow (see [Opting out](#opting-out)), so work and commit in the **owning
project's** main checkout as that workflow directs (in a polyrepo session that is `git -C
"$owner"`, never the session root); exit `2` means the configured workflow is unknown — **stop and
ask**, never guess. This policy does not apply under `trunk`:

```bash
bash "$DEV_BOT_ROOT/src/agentic/git/tools/worktree.sh" enabled "${project[@]}"
```

### Branch-fallback-worktrees

The task branch goes in the **main checkout**; a worktree only when the main checkout is busy and
the user agrees. Already on this task's branch, in the main checkout or in a linked worktree —
continue there; never start the task twice. Otherwise, before the first edit:

```bash
bash "$DEV_BOT_ROOT/src/agentic/git/tools/worktree.sh" start <branch> "${project[@]}"
```

- **Exit `0`** — the main checkout was free. The tool switched it to the default branch, pulled it
  with `--ff-only` and created `<branch>` from `origin/<default>`. Work and commit in the main
  checkout; the pull request and review loop are those of the Worktrees workflow. `worktree.sh push
<branch>` publishes it from the main checkout; at finish there is no worktree to `remove`.
- **Exit `3`** — busy: uncommitted or untracked files; unpushed commits on the current branch or on
  the local default branch; a feature branch with no upstream, or whose upstream is gone without a
  merged pull request at its `HEAD`; a feature branch without a pull request; a detached `HEAD`; a
  failed fetch or any check that could not run. The default branch with no upstream counts as
  tracking `origin/<default>`. The output names the branch and
  each reason. Ask: _"The main checkout has unfinished work on `<branch>`. Should I open a new
  worktree for this task?"_ Yes → `create` as below and work there. No → stop and wait. Never
  commit, stash, discard or switch away the work that made it busy.
- **Any other exit** — the tool refused or crashed (the branch exists, the default branch cannot
  fast-forward). Report the message and ask; never redo it with plain git.

**Resume a task.** When the task's branch already exists — a pull request whose review continues after
another task took the main checkout — run `worktree.sh resume <branch> "${project[@]}"` instead of
`start`. It prints where the branch is already checked out (continue there); otherwise it runs the
same check, and on a free checkout switches it to the branch (exit `0`). It first fast-forwards the
branch to its upstream, and refuses (exit `1`) one whose upstream is gone (probably merged), never
pushed, pushed without an upstream (the message gives the `git branch -u` fix) or diverged — and
one a rebase or bisect holds in another worktree, which git names: finish or abort it there first.
It needs git >= 2.35. Busy is exit `3` and the same question; yes runs
`worktree.sh create <branch> --existing "${project[@]}"`,
which opens a worktree on the existing branch.

`worktree.sh checkout-state` runs the same check and switches nothing (it fetches `origin` with `--prune`): exit
`0` is free, `3` busy, and any other exit is a failure to report, never a free checkout.

**Stay on your branch.** Once your branch is pushed and has a pull request, another session may
switch the main checkout. Before every edit and every commit, check that `git branch --show-current`
still names your task branch; if it does not, stop and ask.

**Several repositories.** Run `checkout-state` in every repository the task touches before the first
`start`; if any is busy, ask before touching the others.

When the `worktrees` workflow is in use — or the user chose a worktree above — detect where you are:

```bash
git rev-parse --git-dir --git-common-dir
```

- **Two different paths** — you are already in a linked worktree. Work and commit here; this
  policy is satisfied.
- **The same path** — you are in the main checkout. Create a worktree **before the first edit**:

```bash
bash "$DEV_BOT_ROOT/src/agentic/git/tools/worktree.sh" create <branch> "${project[@]}"
```

`<branch>` is a descriptive name for the task — `feat/add-login`, `fix/null-token`. The tool:

- fetches `origin` and bases the new branch on `origin/<default>` — never on the main checkout's
  current branch, and never with an upstream (`--no-track`);
- puts the worktree at `<devbot_dir>/worktrees/<slug>` (default `.agents/worktrees/`), keeps that
  directory out of `git status`, and prints the absolute path;
- hard-links `vendor/` and `node_modules/` from the main checkout into the new worktree — override
  with `--link <dir>` (repeatable) for other ecosystems, or skip with `--no-link` (see
  [Dependencies](#dependencies));
- brings over the runtime state the main checkout has — `.kube/` and `.certs/` linked, `.env` and
  the gitignored devbot configs copied — so the project's own commands work in the worktree on the
  first try (see [Runtime state](#runtime-state));
- warns but proceeds if the main checkout is dirty.

The main checkout's branch is never switched. The tool fails if the branch or worktree path
already exists.

Nothing in this flow depends on the main checkout's branch or its local state: the worktree is cut
from `origin/<default>`, the commits live on the worktree branch, and finishing pushes that branch
and opens a pull request. Leave the main checkout wherever it happens to be.

## Work in the worktree

The worktree is a separate checkout: **all edits use absolute paths under the printed worktree
path**, and **all git commands run with `-C <worktree>`**. It has no `.agents/` runtime farm —
skills, tools, and memory are served from the main checkout.

```bash
W="$(bash "$DEV_BOT_ROOT/src/agentic/git/tools/worktree.sh" create feat/add-login "${project[@]}")"
# edit "$W/src/..."
git -C "$W" add src/...
git -C "$W" commit -m "feat: add login"
```

Commit exactly as `devbot:git-commits` and `devbot:git-atomic-commits` describe — the commits just
land on the worktree branch.

## Worktree preflight

If the project's Makefile provides them, boot the worktree with its own targets:

- `make up-worktree` — starts the shared stack from the main checkout, then boots this worktree.
  `make up` is the main-checkout path and refuses inside a worktree.
- `make bootstrap-phpunit` — creates and migrates the `_phpunit` database that `make t` and
  `make unit` need.
- `make test-bats` — runs the bats suite with `BATS_LIB_PATH` pointed at the global npm root,
  installing `bats-assert`/`bats-support` there if missing. Raw `bats` cannot find those libs.

When the project defines neither, use its own documented boot and test targets.

`worktree.sh create` copies `storage/cache/static_analysis` from the main checkout, and
`worktree.sh remove` copies it back, so static analysis starts warm.

In a project whose PHP language server roots at the main checkout, `.agents/worktrees/**` is excluded
from its index; use that project's static-analysis and test targets as the authoritative check for
worktree code.

### Resolve the path, never rebuild it

The directory is the branch's **slug**, not the branch name — `feat/add-login` lives in
`feat-add-login/`. A path assembled from the branch name points at nothing, and the resulting
`fatal: cannot change to '…': No such file or directory` reads like a worktree that vanished.

Ask the tool instead — it reads git's own registration, so it also finds a worktree someone placed
elsewhere:

```bash
W="$(bash "$DEV_BOT_ROOT/src/agentic/git/tools/worktree.sh" path feat/add-login "${project[@]}")"
```

`create` prints the same path for the worktree it just made, `list` shows every worktree under
`<devbot_dir>/worktrees/`, and `push`/`remove` take the registered path from the same lookup. Never
retype a path from memory, never derive it from the branch name, and never hand a branch-shaped
path to a human to run.

Two more ways the same error is produced:

- a **relative destination** passed to `git -C <repo> worktree add` is resolved from inside `<repo>`,
  so a path already carrying the repo prefix — `repo/.agents/worktrees/x` — nests into
  `repo/repo/.agents/worktrees/x`. Always pass an absolute path.
- `git worktree remove <relative path>` fails with `is not a working tree` while the worktree is
  still registered. Pass the absolute path, or use `worktree.sh remove <branch> "${project[@]}"`.

`create` verifies the new worktree is readable before it returns, retrying briefly. Worktree
directories have been observed unreadable for a short window on some filesystems (ecryptfs home
directories among them), and that window was reported as the worktree vanishing; if it persists,
`create` fails naming the branch and the command that resolves it, instead of printing a path
nothing can use.

## Dependencies

A fresh worktree contains only tracked files, so gitignored dependency dirs are absent. `create`
hard-links `vendor/` and `node_modules/` from the main checkout into the worktree, so builds and
tests run without re-installing them. Name the dirs explicitly for another ecosystem:

```bash
bash "$DEV_BOT_ROOT/src/agentic/git/tools/worktree.sh" create feat/x "${project[@]}" --link .venv              # .venv only
bash "$DEV_BOT_ROOT/src/agentic/git/tools/worktree.sh" create feat/x "${project[@]}" --link libs --link build  # several
bash "$DEV_BOT_ROOT/src/agentic/git/tools/worktree.sh" create feat/x "${project[@]}" --no-link                 # none
```

Any `--link` replaces the defaults (`vendor`, `node_modules`). Linking is best-effort: it warns per
case rather than failing, and the worktree stays usable.

- **The source dir is missing from the main checkout** — install it in this worktree, or in the main
  checkout so every worktree created afterwards links it. `create` refuses an existing path or branch,
  so the worktree in hand is fixed by installing there, never by re-running `create`.
- **The dir is already present in the worktree** — left untouched: a tracked dir of that name arrived
  with the checkout and is not replaced by a link.
- **The hard link failed** — install dependencies in the worktree yourself.
- **The checkout declares no manifest for it** (no `package.json` for `node_modules`, no
  `composer.json` for `vendor`) — the dir is not used here, the warning says so, and `--no-link`
  drops it.

Linked files share inodes with the main checkout: a build that **writes** into a dependency dir in
the worktree also mutates the main checkout's copy. Treat linked deps as read-only; when a tool must
write there, drop only that default — `--link vendor` when `node_modules` is the write-heavy one,
`--link node_modules` for the reverse — because any `--link` replaces the dependency defaults while
the runtime state still arrives. `--no-link` is for when both must go, and it skips the runtime state
below; restore one by hand and add its `/<name>` line to `$(git -C <worktree> rev-parse --git-path
info/exclude)`, so the worktree stays clean and `remove` is not refused. A project's own `.gitignore`
substitutes only when its entry carries no trailing slash — `/.env` matches the copied file, but a
pattern ending in `/` never matches a symlink like `.certs`.

## Runtime state

A project that keeps its configuration outside git — a kubeconfig, the certificates it trusts, the
`.env` its Makefile includes — cannot run its own commands in a bare worktree: the make target dies
on the missing file before it starts. `create` brings them over from the main checkout when they
exist there, so the first command works.

- **Copy what the project derives per worktree, link what it shares.** `.env` is copied; `.kube/` and
  `.certs/` are symlinked. On a file the project rewrites per worktree a link is a write-through:
  `sed -i` replaces the link, so the worktree silently diverges, while `>>` appends into the **main
  checkout's** file, which is how one worktree's database names and git paths end up in the main
  `.env` for good. The kubeconfig and certificates are linked because the writes tools make to them
  (token caches, `update-kubeconfig`) are meant to be shared.
- **The devbot configs are copied for the same reason `.env` is.** `.devbot.global.jsonc` and
  `.devbot.project.jsonc` are gitignored and machine-local, so a worktree without them makes every
  devbot tool fall back to the global defaults: the wrong module set, the wrong harness, the wrong
  `devbot_dir`. The global one is read from `$DEV_BOT_ROOT`, so the copy only bites where the
  project _is_ the install; in a consumer checkout it is inert.
- **The baseline hash is deliberately not copied.** `.devbot.project.sha` records the wiring that
  matches those configs, and `create` writes no wiring. Copying it would make the hash match in a
  tree that has none, so the first `devbot` start would skip the reinit and launch a bare harness.
  Left behind, that start reinits from the copied config and writes a correct baseline.
- **Neither file refreshes itself.** `devbot reinit` keeps an existing project config, so a worktree
  created before the main checkout's config changed keeps the snapshot: re-copy the two files, or
  run `devbot update` for the global one.
- **A worktree is never registered as a project.** `devbot init` registers its directory in the
  install's global config; it skips a linked worktree, because the main checkout it belongs to is
  already registered. `create` puts its worktrees inside that checkout, so the registry's
  longest-prefix match still resolves them — but a worktree added by hand outside it resolves to
  nothing, which is the price of not leaving dead paths in the registry.
- **The copy is a snapshot, taken at `create`.** Later edits in either checkout do not reach the
  other. A project whose targets derive `.env` values from the checkout (database names, host paths)
  rewrites them on its first run in the worktree — that is the intended refresh, not a bug. The
  worktree holds its own copy of whatever the file contains, secrets included, until `remove` deletes
  it with the directory.
- **A worktree created before the devbot-config copy still has the link.** `create` never replaces a
  path that already exists, so an in-flight worktree keeps its append-into-main behaviour; replace it
  by hand with `rm <worktree>/.env && cp -p <main-checkout>/.env <worktree>/.env`, both paths absolute
  so it is safe from either directory. The ignore entry is already there.
- **Absent state is silent.** Unlike a dependency dir, no runtime state is not a defect: the project
  simply keeps none. `--no-link` produces a worktree with none of it.
- **`--link` does not disturb it.** That flag names dependency dirs; the runtime state still arrives.
- **A path already in the worktree wins** — a tracked file of that name arrived with the checkout
  and is not replaced. The warning says so.
- **The ignore entries are permanent, and repository-wide.** They live in the repository's
  `info/exclude`, which every worktree and the main checkout share, so a name brought over once — a
  runtime path here, or a `--link` dir — stays ignored there for good: an untracked `.env` or
  directory of that name in the main checkout stops appearing in `git status`. To recover, delete the
  line from `.git/info/exclude` — runtime paths are listed under
  `# >>> DEVBOT - linked runtime state`, `--link` dirs under
  `# >>> DEVBOT - linked dependencies` — and a live worktree that still has that name then shows it
  untracked with `remove` refusing until the line comes back. `--no-link`
  only prevents the entry being written, so it is prevention, not a cure. Every write to that file
  is serialised under a lock beside it: a run waits while another holds it, takes over a lock whose
  owner stopped reporting itself, and fails after two minutes rather than writing unlocked, so two
  overlapping runs cannot lose each other's entries.

The links do not make a worktree equal to the main checkout. Anything the project derives from its
own path still differs — a Makefile using `$(CURDIR)` to name a host path renders the worktree's
directory, which cluster manifests reject as an immutable-field change. Such a project has to derive
that value from the checkout instead, e.g.
`dirname "$(git rev-parse --git-common-dir)"` (the common dir is `<main>/.git` from a worktree, and
`.git` from the main checkout — relative, so resolve it against `$(CURDIR)`); no linking can fix it.

## Running builds and tests

Run builds, tests, and other project commands **from the worktree root**, through the project's
containerised runner (e.g. its `make` targets) — not against the main checkout's container.
Container tooling that scopes its compose project to the working directory already isolates each
worktree, so parallel agents get their own container, volumes, and test run; where the project does
not, give the runner a worktree-scoped project or container name. Compose scoping covers container,
network, and volume **names** — not published host ports, which stay host-global: a fixed host-port
mapping collides when two worktrees start that service, so worktree-scope the ports or avoid
starting host-port-bound services per worktree.

## Finish

Finishing means pushing the worktree branch and opening a pull request — nothing is merged, checked
out, or otherwise changed locally:

```bash
bash "$DEV_BOT_ROOT/src/agentic/git/tools/worktree.sh" push <branch> "${project[@]}"   # push + set upstream
```

Then open the PR against `<default>` with `devbot:gh-create-pr`, and report its URL once
`devbot:git-fixup-commits`'s hand-back gate reports no offenders. `push` only
pushes the worktree branch to `origin` and sets its upstream; it does not touch the main checkout, so
the whole flow is independent of the local situation. Under `branch-fallback-worktrees`, with the task
branch in the main checkout, `push` publishes it from there — and refuses the default branch.

### Squash fixups before merge

Corrections made while the pull request is open are fixups against the branch's own commits. They
must not reach the default branch, so squash them just before merge — after showing the plan and
getting approval:

```bash
# Remember the remote head before refreshing: a fetch hides a force-reset or deletion.
before=""
git -C <worktree> rev-parse --verify --quiet origin/<branch> >/dev/null \
  && before="$(git -C <worktree> rev-parse origin/<branch>)"
git -C <worktree> fetch --all --prune
after="$(git -C <worktree> rev-parse --verify --quiet origin/<branch> 2>/dev/null || true)"
[ "$before" = "$after" ] || { echo "origin/<branch> changed — reconcile before squashing"; exit 1; }
if [ -n "$after" ]; then
  [ "$(git -C <worktree> rev-list --count HEAD..origin/<branch>)" -eq 0 ] \
    || { echo "origin/<branch> is ahead — reconcile before squashing"; exit 1; }
fi
expected_sha="$after"                            # the lease the publish uses
GIT_SEQUENCE_EDITOR=: git -C <worktree> rebase -i --autosquash origin/<default>
if [ -n "$expected_sha" ]; then
  # Publish it through the gated tool — the agent never types a force-push.
  devbot tool git-force-push --cwd <worktree> --branch <branch> --expect "$expected_sha"
else
  # Never pushed: nothing to lease, and a first push needs no force.
  devbot tool worktree push <branch> "${project[@]}"
fi
```

The lease key is the **short** branch name, identical to the refspec destination; a fully-qualified
`refs/heads/<branch>` key can end up not associated with the pushed ref, and git then runs the push
unforced — the agent sees a plain `non-fast-forward` rejection instead of the rewrite landing. Pass
the new head as a sha so the refspec cannot resolve to a different local ref either.

On a branch that has never been pushed there is no lease: publish it deliberately with an ordinary
push after the squash — `worktree.sh push <branch>` (it sets upstream) or `git -C <worktree> push -u
origin <branch>` — no force involved.

A checkout behind `origin/<branch>` stops before the lease is captured — another checkout pushed
commits this one never incorporated.

Base on **`origin/<default>`, never the local default**: local may hold stranded commits, and
rebasing onto it would make them ancestors and publish them. `GIT_SEQUENCE_EDITOR=:` applies the plan
you showed non-interactively; agents have no editor to drive it. Do **not** fetch `<branch>` before
the push — that would adopt a colleague's new tip as the lease and overwrite it; fetch only
`<default>`. The tool refuses unless the project sets `workspace.allow_force_push: true` and always
refuses the default branch; with the switch off, hand the human
`git -C <worktree> push --force-with-lease=<branch>:<expected-sha> origin <head>:<branch>`. See
steps 5–7 of `devbot:git-fixup-commits`.

**Keep the worktree while the pull request is open.** Review feedback is fixed in it, on the same
branch — removing it early strands the follow-up work. Remove it only once the user states the work
is finished **and** the branch is landed — the pull request `MERGED`, or, with no pull request, the
branch an ancestor of `origin/<default>`:

```bash
bash "$DEV_BOT_ROOT/src/agentic/git/tools/worktree.sh" remove <branch> "${project[@]}"  # removes the dir and the environment booted for it; keeps the branch ref
git -C <root> branch -D <branch>   # a squash-merge is not ancestry, so -d refuses
```

`remove` refuses a worktree with uncommitted changes, and neither command discards work — anything
unpushed stays where it is and is reported instead. The finish flow performs this teardown:
`devbot:reconcile-work` step 1 walks every worktree and applies exactly this rule, so a wrap-up does
not leave a landed worktree — or the dev environment booted for it — behind.

The finish flow's memory capture (`devbot:remember-session`) writes vault notes in the main checkout;
`devbot:commit-memories` then copies the capture's files into a **temporary linked worktree**, commits
them as **normal commits** (never fixups) on a memory branch, and opens or appends the standing pull
request titled `chore(agents): commit memories and lessons learned`. The main checkout's checked-out
branch is never switched, and the task's pull request carries only its work commits — never memory.

Memory branches are not task worktrees: the temporary worktree is removed after the push, and the
standing pull request is the notes' home until it is merged. Never put vault commits on a task branch,
and never base a task branch on the local default to pick up stranded commits: `create` bases new
branches on `origin/<default>`, so a stranded local commit does not ride along automatically. When you
find one, say so and name it, then let the user decide how it reaches origin. Do not reset, rebase, or
push it, and do not widen a new worktree's base to carry it on your own.

### Tearing a worktree down

`remove` handles the compose environment and the directory. Two artifacts are **project-specific**,
so the tool cannot know them and they survive it — check both **before** the removal runs, in this
order:

1. **Its databases** — the per-worktree database names the project derives from the slug, on a
   server it shares with every other worktree. [Drop them](#drop-the-worktrees-databases) first.
2. **Its hosts entries** — the `init-hosts` lines the worktree added, still resolving to a container
   that is about to stop. [Remove them](#remove-the-worktrees-hosts-entries) next.
3. `worktree.sh remove <branch>` — containers, volumes, networks, then the directory.
4. `git branch -D <branch>` — the local ref, only once the worktree is gone.

Read the project to name them: `Makefile.proj.mk` declares `init-php`/`init-hosts`, and its compose
file names the server. A project that isolates neither has nothing to do here — say so in the report
rather than skipping silently.

### Drop the worktree's databases

`remove` tears down the worktree's containers but knows nothing about per-worktree databases.
Where a project isolates databases per worktree — a
dev-tools consumer rewrites `.env` to the worktree slug (`<slug>` and `<slug>_phpunit`) on a
**shared** database server — those databases survive the worktree and accumulate. Drop them in
the same cleanup, **before** `remove`, reading the project's own convention (`Makefile.proj.mk`
`init-php` and its compose file) for the exact names and server. For a dev-tools project the
databases live on the shared MariaDB/Mongo:

```bash
# MariaDB
docker exec shared-db-1 mariadb -uroot -ptest \
  -e 'DROP DATABASE IF EXISTS `<slug>`; DROP DATABASE IF EXISTS `<slug>_phpunit`;'
# MongoDB — the convention rewrites DB_MONGO_DATABASE to the same slug.
# mongosh has no `-e`: the eval flag is `--eval`.
docker exec shared-mongo-1 mongosh --quiet \
  --eval 'db.getSiblingDB("<slug>").dropDatabase(); db.getSiblingDB("<slug>_phpunit").dropDatabase();'
```

### Remove the worktree's hosts entries

A worktree's `init-hosts` also added its hosts to the hosts file — `<dir>.<base>.get-e.local`
plus any project-specific ones — and they linger after `remove`. Remove them in the same
cleanup. `host-requirements/run.sh` (run by `make up`) keeps the hosts file writable, so the
project's helper does it without elevation:

```bash
scripts/ensure-hosts.sh --remove <the hosts the project's init-hosts adds>
```

Read the project's `Makefile.proj.mk` `init-hosts` for the exact names — the same literals the
recipe adds, with `${WORKTREE_PREFIX}` (the worktree directory and a dot) in front.

### The worktree's containers

`remove` tears the environment down itself. A worktree booted with `make up-worktree` runs a compose
project scoped to it (`<slug>-<main checkout>`) from its own `.docker/`, and those containers would
otherwise outlive the directory, running against bind mounts that no longer exist. `remove` finds
them from the labels compose stamps — `com.docker.compose.project` **and**
`...project.working_dir` — stops them with a 10 s grace period, removes them with their anonymous
volumes, then removes the volumes and networks **those containers were attached to**, read from the
containers before they stop.

Ownership is that attachment, not the name. A volume or network carries only the project label, and a
project name is derived from the worktree's directory name — two checkouts of the same repository can
share one. So anything wearing the project label that no container here used is kept and reported, as
is a volume another container still mounts, and one the daemon cannot be asked about: a failed query
is not proof the volume is free. A network is recreated by the next `up`. `--keep-env` skips the
teardown entirely, for a stack you still want to inspect.

It runs after the dirty check, so a removal refused for uncommitted work leaves the environment
running. A teardown that fails — or a docker that is absent or not answering — is reported and the
removal proceeds; `devbot:reconcile-work` step 1 sweeps the environments an earlier teardown missed,
including those whose directory is already gone.

Not with `docker compose down`: `-p` names the project but never loads _its_ configuration, so a `down`
run from a checkout that has a compose file of its own resolves the wrong stack, and once the directory
is gone there is no file left to load.

When the project has its own teardown target (`make down-worktree`), it is still worth running first
while the directory exists: it also removes the worktree's hosts entry, which the section above
covers.

A worktree that **stays** keeps its environment: a pull request still open is fixed there, and the
next session boots into the running containers.

## Opting out

The `worktrees` workflow is the project default. A project (or the global config) selects another
workflow with:

```jsonc
// .devbot.project.jsonc
{ "workspace": { "workflow": "trunk" } } // or "branch-fallback-worktrees"
```

Agents then follow that workflow. `trunk` edits and commits on the default branch, and
`worktree.sh create` refuses with a `FATAL:` — raw `git worktree` is still available to a human who
wants one anyway. `branch-fallback-worktrees` keeps the branch and pull request but works in the main
checkout (see [Branch-fallback-worktrees](#branch-fallback-worktrees)).

## See also

- `devbot:git-commits` — message craft and the history-rewrite safety rule
- `devbot:git-atomic-commits` — grouping, ordering, and branch creation
