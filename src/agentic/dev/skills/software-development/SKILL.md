---
name: devbot:software-development
description: "Load at session start in every project where code is written, changed, or committed. Use when writing, changing, or reviewing code."
---

# Software Development

Generic craft rules that apply to writing, changing, and committing code — independent of language, framework, or role. This is the hub skill; stack-specific craft lives in plain reference files under `annexes/`: technology-neutral design rules in `annexes/system-design/` (`message-bus.md`), PHP-specific ones in `annexes/php/` (`php-rules.md`, `laravel.md`, `message-bus.md`, `phpunit.md`), read only when working with those technologies.

## When to Apply

- Any task that writes, modifies, or removes production code
- Any task that commits code
- Any task that writes or reviews tests

## Workflows

A workflow is the end-to-end way a task is carried through the project: how it starts, where its
commits land, how it is reviewed, and where it stops. Select it in this order — the first match wins:

1. **Explicit user instruction** — when the user names a workflow or asks to deviate from the
   configured one, follow it for that run.
2. **Project configuration** — `workspace.workflow` in `.devbot.project.jsonc`, falling back to
   `workspace.workflow` in `.devbot.global.jsonc`, then to `worktrees`. The retired root `workflow`
   and `worktrees` keys are not read: `devbot init` migrates them into the block. In a polyrepo
   session _the project_ is the
   **owning project** of the task's files — resolve it first (the `where` tool, or
   `devbot tool where <path>`; it also reports the workflow and `commit_memory` in force),
   never the polyrepo root, and run the workflow's repo-scoped steps in that owner.
3. **Default** — the [Worktrees workflow](#worktrees-workflow) when no configuration names one.

**The finish flow publishes.** Two wrap-up steps always publish a branch and a pull request, whatever
the workflow: `devbot:commit-memories` (the captured memory notes) and `devbot:improve-reviewing`
(the reviewer gaps a review loop exposed). Their pull request is the review, so the trunk workflow's
"no pull requests" rule and its push gate do not apply to them.

**Check in after every step.** In an interactive session, end each step with a two-line report — what
you did and what comes next — and ask the user whether to continue or change something. Do not start
the next step until they answer. Runs with no human to answer are the only exception: the unattended
drivers — `devbot:auto-dev` and `devbot:full-review-loop` — skip the check-ins, and a delegated
subagent reports to its orchestrator instead.

### Worktrees workflow

The default. Each task gets its own branch in a linked worktree and is carried to an open pull
request; nothing is merged.

1. **Resolve the task** — the task is what the user asked for, or the content of a file path or URL
   they gave. With nothing to go on, ask before doing anything else.
2. **Assess progress** — never assume a fresh start. Collect the default branch, the commits already
   on the task's branch, any pull request in **any** state (`gh pr list --head <branch> --state all --json number,url,state,mergedAt` — a query restricted to open pull requests cannot tell a merged or closed one from none at all), and `git status --porcelain`; report the state in three lines and resume at the first incomplete step. The branch is the task's identity:
   continue it rather than cutting a new one, never reopen a closed pull request, and never stash or
   discard changes that are not this task's.
3. **Work in the task's worktree** — when the assessment found the task already in a linked
   worktree, continue there; never create a second one. Only when the task is not in a worktree yet,
   create it before the first edit from the main checkout (`worktree.sh create <branch>` per
   `devbot:git-worktrees`). All edits use the worktree's absolute paths and all git commands run
   with `-C <worktree>`.
4. **Work the task** — implement what remains of it in small atomic commits
   (`devbot:git-atomic-commits`).
5. **Self-review and fold the fixes in** — when the task is done, delegate a review of the whole
   changeset against the default branch to the session's code reviewer, following the session's
   review gate (devbot asks the user first and delegates to `@reviewer`; an autonomous run delegates
   straight away to `@code-reviewer` as `devbot:auto-dev` directs), and address every finding as your
   own recommendation (`devbot:address-review`). Record each fix as a fixup against the commit it
   corrects. Before the branch is pushed, squash the fixups into their targets with an interactive
   rebase (`git rebase -i --autosquash origin/<default>`), showing the plan and getting approval
   first as `devbot:git-fixup-commits` requires — the branch is still local, so this rewrites only
   your own commits. The branch that gets pushed carries no fixup! commits.
6. **Open the pull request and run the review loop** — only once step 5 is clean, push the branch and
   open the pull request with `devbot:gh-create-pr`, which owns the local-review question and opens
   without a reviewer; it runs the remote review loop by default — skipped only when the human said so
   for that pull request, and taken over by `devbot:full-review-loop`, which owns both squashes. On
   GitHub that loop is `devbot:review-loop` — the reviewer-agnostic loop — driven through
   `devbot:gh-review-loop`, the Copilot adapter, until a round introduces no new findings **and**
   every required check is green with the pull request mergeable. On another host it is the same loop
   with that host's reviewer: its mechanics are the host's, so ask rather than invent them.
   `devbot:review-loop` carries the loop's mechanics — convergence, the fixup discipline, the answer
   rule and the finish; `devbot:gh-review-loop` adds Copilot's request, wait, review effort and CI
   gate.
7. **Hand back** — run the hand-back gate in `devbot:git-fixup-commits` against the published head,
   and hand back only when it reports no offenders: a branch whose
   local squash was never pushed still fails it. Then stop and report the pull request and its URL
   (`devbot:gh-create-pr`). Publishing the pre-merge squash needs a force-push: use the
   `git-force-push` tool when the project sets `workspace.allow_force_push` to `true`, otherwise
   hand the user the exact command and report the pull request as not ready until it lands. You
   never merge it.

### Branch-fallback-worktrees workflow

The Worktrees workflow, except that a single active task works in the main checkout. Every task still
gets its own branch and pull request; a linked worktree is created only when the main checkout is
busy and the user agrees. Only step 3 differs:

3. **Start the task branch** — when the assessment found the task already on its branch, in the
   main checkout or in a linked worktree, continue there; when it exists but is checked out nowhere,
   run `worktree.sh resume <branch>`. Otherwise run `worktree.sh start <branch>`
   per `devbot:git-worktrees` before the first edit. The tool decides, not you, whether the main
   checkout is busy: uncommitted or untracked files, unpushed commits (on the branch or on the
   local default branch), no upstream or a gone one with no merged pull request at `HEAD`, a
   feature branch without a pull request, a detached `HEAD`, or a check that could not run. Free — it pulls the default
   branch with `--ff-only` and creates the branch in the main checkout. Busy — ask _"The main
   checkout has unfinished work on `<branch>`. Should I open a new worktree for this task?"_; yes
   creates one (`worktree.sh create <branch>`, or `create <branch> --existing` after a busy `resume`),
   no stops. A task spanning several repositories
   checks every one first and asks if any is busy. Before every edit and commit, confirm `HEAD` is
   still the task's branch; if not, stop and ask.

### Trunk workflow

Work directly on the default branch, review locally, and stop for the user's gate before pushing.
There are no pull requests. The worktree-first rule in `devbot:git-worktrees` belongs to the
Worktrees workflow; this one commits on the default branch.

1. **Resolve the task** — as in the Worktrees workflow.
2. **Assess progress** — collect the default branch, the commits not yet pushed, and
   `git status --porcelain`; report the state in three lines and resume at the first incomplete step.
   When the checkout is not on the default branch, stop and ask whether to switch to it or to follow
   the Worktrees workflow instead.
3. **Work on the default branch** — implement what remains of it in small atomic commits
   (`devbot:git-atomic-commits`). No branch, no worktree, no pull request.
4. **Self-review** — delegate a review of the commits against `origin/<default>` to the session's
   code reviewer under the same gate, and address every finding as your own recommendation
   (`devbot:address-review`).
5. **Hand back before the push** — stop and report. The user gates the push to `origin/<default>`;
   you never push the default branch yourself.

## Stack-Specific Instructions (MUST)

Before writing or reviewing code, identify the stack, then **read** the matching annex file(s):

| Stack detected             | Read                                                                                               |
| -------------------------- | -------------------------------------------------------------------------------------------------- |
| PHP (any)                  | `annexes/php/php-rules.md`                                                                         |
| Laravel                    | `annexes/php/php-rules.md` + `annexes/php/laravel.md`                                              |
| Message bus (any language) | `annexes/system-design/message-bus.md`                                                             |
| `<ORG>/message-bus` (PHP)  | `annexes/php/php-rules.md` + `annexes/system-design/message-bus.md` + `annexes/php/message-bus.md` |
| PHPUnit tests              | `annexes/php/php-rules.md` + `annexes/php/phpunit.md`                                              |

Read the annex _before_ implementing or reviewing — not after. Stack detection is per task, so re-check when the task changes stack.

### Message bus transactions (MUST verify)

When the task touches a message bus, never assume command and event handlers run inside a DB
transaction: read the bus configuration — the project's own file **and** the framework or package
default it falls back to — and know which way it is before writing or reviewing a handler.
`annexes/system-design/message-bus.md` carries the rule, the pipeline facts that break it, and the
consequences for each answer; `annexes/php/message-bus.md` carries the `<ORG>/message-bus` keys.

## Preemptive Context Skill Loading

On first load, load `devbot:git-commits` preemptively if it is not already loaded — every commit
depends on the shared rules it carries. Reading this file is not a substitute: the message anatomy
is defined there, and the Commit Protocol below deliberately does not restate it.

Do **not** preload the other commit-technique or test skills. They fire from their own triggers:

- `devbot:git-conventional-commits` — when wording a commit message
- `devbot:git-atomic-commits` — when splitting or ordering commits
- `devbot:git-fixup-commits` — when correcting a commit unique to the branch
- `devbot:make-tests` — when writing tests or choosing a test strategy

The **Testing Discipline** section below is the owned tests-first rule — it is why the vendored
`test-driven-development` skill is not loaded or needed. Do not reach for it for the red-green loop.

### Invoke a skill by its bare id

A skill's id is its directory name — `reconcile-work`, `git-commits` — and the frontmatter `name` is
only a display label. The available-skills list advertises a namespaced id (`devbot:reconcile-work`),
and passing that works because the `skill-name-resolver` plugin rewrites it to the id the host
actually registered (`devbot:x` → `x`, `hooks/skill-name-resolver.ts`). Where the plugin is absent —
an older 2.x build, or a session started with the plugin dependencies skipped — the same call answers
`Unable to load skill` (anomalyco/opencode#64427). When that error names a skill you can see in the
list, retry once with the bare directory name before falling back to reading its `SKILL.md` from
`.agents/skills/` or `src/agentic/` — never conclude the skill is gone, and never silently skip it.

## External documentation

For a library, framework, SDK or API question, prefer the official documentation over memory:
use `context7` (`resolve-library-id` → `query-docs`) when the MCP is available in this project;
otherwise fetch the vendor docs with `webfetch` (prefer a known URL); reserve `websearch` for
current web information — it costs roughly ten times more per call. Check the installed version
first — a docs answer for the wrong major version is worse than no answer.

In a Code Mode `execute` script a namespace's tools are indexed by their kebab-case MCP ids:
`tools.context7["resolve-library-id"]` and `tools.context7["query-docs"]` — never a camelCase method;
`search({ namespace: "context7" })` returns the exact paths and signatures.

## Code-Quality Principles

### Optimal over easy

- When you know the proper fix or pattern and a quicker inferior alternative exists, lead with the proper one — effort is the human's decision factor, not yours.
- Presenting options: label which is optimal and which is expedient, with the trade-off. Recommend the one you'd defend in review — the simplest option that fully solves the problem, never the one that's merely easiest to implement.
- Never implement the expedient option without the human explicitly choosing it — including as "temporary" or "for now".

### Simplicity first

- Minimum correct code — the simplest implementation that fully solves the problem; nothing speculative. A shorter fix that only partially addresses the root cause is not "simpler", it's incomplete (see Optimal over easy).
- No features beyond what was asked — but do surface and recommend the proper fix when the ask is suboptimal; effort is the human's call.
- No abstractions for single-use code; no flexibility or configurability that wasn't requested; no error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

### No silent assumptions

- Three-way split for every fact you rely on: verifiable → verify with tools before citing; stated by the human → use it; neither → ask.
- Never assume the state of systems you can't inspect — production databases, live configuration, deployed versions, credentials. Ask, or state the assumption explicitly and get confirmation before building on it.
- Surface assumptions in every plan or proposal as a one-line "assuming X" list — wrong assumptions compound, naming them is cheap.
- When the request has multiple interpretations, present them — don't pick silently.
- When something is unclear, stop, name what's confusing, and ask.

### Surgical changes

- Touch only what you must; clean up only your own mess.
- Don't "improve" adjacent code, comments, or formatting while making your change.
- Unrelated dead code → mention it, don't delete it.
- Remove only orphans YOUR change created (now-unused imports/variables/functions); leave pre-existing dead code unless asked.
- The small, clearly-correct adjacent defect is the exception — see Small-fix perfectionism.

### Small-fix perfectionism

- The ask-first rule covers decisions, not trivia. Spot a small, clearly-correct, low-risk defect in code you're already touching → fix it directly as part of the task, don't ask — and note it in your summary (one line: what and why).
- Fix directly when the defect is: trivial and unambiguous (typo, stray whitespace in a string, wrong fallback, missing null-check, copy/paste slip); low-risk (doesn't change behaviour beyond correcting the defect); in or adjacent to code you're already editing.
- Still ask first when the change: alters behaviour beyond the defect or changes a public contract; reaches outside the current change's blast radius; needs design, product, or architectural judgment; is risky enough to warrant a test first.
- Test: would a careful senior engineer make this fix without discussing it? Yes → fix. No → surface.

### Conventions and reuse

- Match existing codebase patterns — point out which pattern you're following.
- Use descriptive names that state intent (`isRegisteredForDiscounts`, not `discount()`).
- Reuse existing components before writing new ones.

### Comments

- **Only where the code would otherwise look odd.** A comment exists to stop a reader asking "why is this here?" — a workaround, a deliberate ordering, an unusual constant. Everything else (the _why_ of the change, narration, what the code already says) belongs in the commit body, where `git log` can find it.
- **Hard limit: 2 lines of 52 characters each.** That is the whole budget, and it includes the ones that feel justified. If the thought does not fit, the code needs a better name or an extracted function, not more prose.
- **A little-known call is an extraction, not a comment.** Pull it into a function named for its intent (≤ ~32 chars): the name states the purpose and the extraction is testable.
- **Docblocks are for contracts, not prose** — only when the signature cannot carry it (non-obvious side effects, ordering, units, a surprising return) or a static-analysis tool requires one. Same budget applies wherever the tool allows.

## Testing Discipline

### Tests first, always

- Classify the task before coding: adding new behaviour; changing existing behaviour (a bug fix is changing incorrect behaviour); or changing code without changing behaviour (refactor, cleanup).
- Before writing any implementation code, write the automated tests. Writing tests is the standing exception to the ask-first rule and cadence — write the full suite without pausing. Then:
  - **New behaviour** — write a comprehensive set of tests asserting the future code complies with the desired behaviour. Confirm they fail against current behaviour (red), then implement to make them pass (green).
  - **Changed behaviour, including bug fix** — write a test asserting the desired behaviour; for a bug, a test that replicates the bug and fails against the current code. Then change the code and confirm the test now passes.
  - **Refactor (no behaviour change)** — first assert the code to be refactored has a comprehensive set of tests; if not, write them or add the missing tests before touching the code. Only then refactor, and confirm the new code still passes the tests.

### Test craft

- Every test must have a reason to exist — "What bug would this catch?"
- Tests should be obvious, not clever.
- Test behavior, not implementation.
- Never write tests that only verify class structure through reflection — tests must exercise code paths and assert observable behavior.
- Test before declaring done — run tests after every code change. Prefer the full suite if it runs in under ~2 minutes, else scoped tests. If no tests exist for the changed scope, write them. Never report completion with broken tests.
- Verification of a behavior change is test-based, never manual — "I ran it and it worked" or "the output looks right" is not proof. When a change alters behavior, update every test that asserted the old behavior (a red test after your change is the signal, not an annoyance) and add tests for behavior that had none; a change whose behavior isn't covered by a passing test is not complete.

## Commit Protocol

**Word no message before loading `devbot:git-commits`.** Its message checklist is normative — the
subject rules, the `Problems:`/`Solutions:` body, and the only exemptions live there and nowhere
else. This section does not restate them, so following it alone is not following the rule.

Commit after every completed, verifiable unit of work. Never push the default branch; push a task
branch only where the selected workflow directs (see [Workflows](#workflows)), and the human decides
when — the guards module blocks a hand-typed force-push for the agent. After a pre-merge squash of a
pull-request branch the rewrite needs a force-push: use the `git-force-push` tool when the project
sets `workspace.allow_force_push` to `true`, and otherwise hand the human the exact
`git push --force-with-lease` command to run (see `devbot:git-fixup-commits`).

Before committing, run the following **in parallel**; all of them must pass before the commit is made:

- **Format tools** — run every applicable `format-*` tool (`devbot:format-md`, `devbot:format-json`, `devbot:format-yml`, …) over the files changed by this commit.
- **Linting tools** — run every applicable `lint-*` tool (`devbot:lint-k8s`, …) over the changed files.
- **Unit tests** — run the test suite. Prefer the full suite; if it takes longer than ~2 minutes, run targeted tests scoped to the change. Write tests if none exist for the changed scope. The `bats-run` tool returns a suite's failures with their diagnostics in one call, so a red run does not need a second command to read.
- **Static analysis** — run it if the project has one.

If any check fails, fix the failure and re-run the checks before committing — never commit with a failing check.

Stage and commit with the `git-commit` tool (`devbot tool git-commit …`): it takes the paths explicitly, so a foreign staged entry stays out, and `--fixup <sha>` records a correction in the same call. `--fixup <sha>` takes no `-m`/`--message-file` — git writes the fixup message (`amend:<sha>` is accepted; `reword:<sha>` needs an editor, so run git directly).

Commit style:

- **Conventional messages** — write commit messages in Conventional Commits format (see `devbot:git-conventional-commits`).
- **Atomic commits** — one logical change per commit; each commit builds and reviews on its own (see `devbot:git-atomic-commits`).
- **Partial staging** — when a file holds unrelated changes, stage hunks selectively with `git add -p` rather than the whole file (see `devbot:git-advanced-operations`).
- **Fixup commits** — when a commit needs a correction and it is unique to the current feature branch, record the fix with `git commit --fixup` against the earlier commit rather than creating a new standalone commit. This is the required form on a feature branch; the fixups are squashed into their targets before the branch is merged (projects commonly enforce this with a no-fixup CI guard) and must never be recorded on the default branch itself (see `devbot:git-fixup-commits`).
- **Worktree first, no silent exceptions** — commit from a linked worktree (under `branch-fallback-worktrees`, from the task's branch wherever `worktree.sh start` or the user put it). If you believe a worktree commit will not take effect (harness-consumed tooling), ask the user instead of silently working in the main checkout; a user-approved main-checkout commit is staged and committed by pathspec (see `devbot:git-worktrees` and `devbot:git-commits`).

## Cross-Cutting Rules

- **Migrations ship in their own atomic commit — never with a DB BC break.** A task with a database migration ships in 2–3 commits/PRs: (1) **expand** — an additive migration (new nullable column/table) so old and new code both work; (2) **migrate** — the new code against the migrated schema; (3) **contract** — a follow-up migration removing now-unused columns/tables once the old code is retired. Never drop/rename in place, and never bundle a destructive migration with an additive one or with the code that depends on it. See `deprecation-and-migration`.
- **CLI failure prefixes** — when writing CLI scripts (`.sh`, `.ts`, `.py`, or any CLI entry point), always emit failure information with one of these prefixes: `WARN:` when there's a hint something might be wrong; `ERROR:` for a recoverable error; `FATAL:` when no recovery is possible and the script fails.
- **Python files must parse** — if a task creates or modifies `.py` files, run `python3 -m py_compile <file>` on each before commit. Catches SyntaxError-level issues caused by indentation bugs.
- **Surface pre-existing issues** — any pre-existing issue identified while executing a task must be clearly explained and explicitly proposed for follow-up work at the end of the task. The codebase must always be in perfect shape, as far as we know.

## See Also — Annexes

The annexes are plain reference files under `annexes/` — **not loadable skills**. Which one to read is decided by the [Stack-Specific Instructions](#stack-specific-instructions-must) table at the top of this skill; do not infer from this list alone.

Technology-neutral design rules:

- `annexes/system-design/message-bus.md` — message bus and CQRS design, transaction boundaries

PHP:

- `annexes/php/php-rules.md` — PHP coding rules
- `annexes/php/laravel.md` — Laravel application conventions
- `annexes/php/message-bus.md` — `<ORG>/message-bus` integration, keys and templates
- `annexes/php/phpunit.md` — PHPUnit test conventions

Foundational context skills loaded preemptively (see [Preemptive Context Skill Loading](#preemptive-context-skill-loading)).
