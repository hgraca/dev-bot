---
name: devbot:shell-strategy
description: "Use when running any shell command — checking that no devbot tool covers the action, then choosing the channel and keeping the output visible."
---

# Shell Strategy

Check first whether a devbot tool already covers the action, then pick the channel — before running
the command, not after it times out. Which channels exist depends on the harness:

| Harness     | Channels                                                                                     |
| ----------- | -------------------------------------------------------------------------------------------- |
| opencode v1 | built-in `bash` tool, or a PTY session (`pty_spawn` / `pty_write` / `pty_read` / `pty_kill`) |
| opencode v2 | one `shell` tool — no PTY; carries `timeout` and `background` options                        |
| claudecode  | its shell tool, with background execution for long runs                                      |

> **opencode v2 — read these three first; the PTY sections below do not apply to you:**
>
> 1. A known-long command (suite, build, install) gets an explicit `timeout` in ms — the default 120 s
>    is too short. Must outlive the turn? `background: true`, end the turn, read the notification.
> 2. Never end a long run with `| tail`, `| head` or `> file` — the output is lost and the run has to
>    be repeated. Let the tool truncate it.
> 3. `devbot tool wait` on the background channel replaces `sleep`; `gh-deploy-watch` / `gh-pr-watch`
>    replace any hand-rolled `gh run watch` loop.

## When to Apply

- Any time you run a shell command — including from inside a skill or workflow.

In a polyrepo project, resolve the owning project of the command
(`devbot tool project-for-path <path>`) and run it from that project's directory,
against that project's container. The polyrepo root's containers are not the
project's.

## Prefer the tool over the shell

Before writing a command, check whether a `devbot-tools` MCP tool already answers the question — the
name is `devbot-tools_<tool>` in opencode and `mcp__devbot-tools__<tool>` in Claude Code. A tool
returns a digest or an exit code, needs no `jq`, and keeps the work visible; a hand-rolled `gh` /
`git` / `rg` / `docker` / `bats` invocation is the fallback, not the default.

- **MUST — the tool before the shell.** When a row below covers the action, call the tool while it is
  available. Never hand-roll the command it wraps, and never assemble the poll loop it already
  implements: a `gh pr checks` or `gh run watch` loop cannot name the failing check and reports a
  timeout the same way as a result.
- **Fallback ladder** — MCP tool → `devbot tool <tool>` on the shell → the raw command, only when
  neither exists or the server is unavailable. Say which fallback you took: an unreachable MCP server
  must never pass as a design choice.
- **The tool's answer is the report** — its digest names the check, its exit code carries the
  outcome. A hand-rolled answer carries neither.
- **Code Mode call shape** — inside an `execute` script a namespace's tools are indexed by their
  kebab-case MCP id: `tools.<namespace>["<tool-id>"]` (e.g. `tools.context7["query-docs"]`), never
  a camelCase method; `search({ namespace })` returns each exact path and signature.

| Action                                             | Hand-rolled (avoid)                               | Tool                                                                                                                               |
| -------------------------------------------------- | ------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| PR state, review arrival, required checks          | `gh pr checks`, `gh run watch`, `sleep` loops     | `gh-pr-watch` (`--until green` for the gate), `gh-deploy-watch`                                                                    |
| Open a pull request                                | `gh pr create`                                    | `gh-pr-open`                                                                                                                       |
| Branch protection and rulesets                     | `gh api repos/...`                                | `gh-configure-repo`                                                                                                                |
| Git state before a commit or a review              | `git status`, `git log`, `git diff`, `git show`   | `git-report`                                                                                                                       |
| Commit named paths                                 | `git add` + `git commit`                          | `git-commit`                                                                                                                       |
| Force-push a task branch                           | `git push --force` (the guard blocks it)          | `git-force-push` — only where the project allows it, else hand the user the command                                                |
| Tag, merge and push a release                      | `git tag`, manual merge/push                      | `tag`                                                                                                                              |
| Publish a GitHub release                           | `gh release create`                               | `release`                                                                                                                          |
| Find code by meaning or by text                    | `rg`, `grep`, `find`                              | `search`, `search-codebase`                                                                                                        |
| Read a symbol, its callers and its callees         | `rg` for the definition, then each call site      | `read-codebase-symbol`, `trace-codebase-calls`                                                                                     |
| Architecture, index status, the impact of a diff   | history archaeology, reading the index by hand    | `summarize-codebase-architecture`, `report-codebase-status`, `query-codebase-graph`, `detect-codebase-changes`, `reindex-codebase` |
| Directory structure                                | `tree`, `ls -R`, `find .`                         | `tree`                                                                                                                             |
| Run one or more `.bats` files                      | `bats <file>` piped into `tail`                   | `bats-run` — `make test` stays the full-suite runner                                                                               |
| A command in the project's container               | `docker exec`, `docker compose exec`              | `docker-exec` — no TTY, so an interactive `-it` stays raw                                                                          |
| Format a markdown, JSON or YAML file               | `npx prettier`                                    | `format-md`, `format-json`, `format-yml`                                                                                           |
| Validate Kubernetes manifests                      | `kubeconform`, `helm template` then `kubectl`     | `lint-k8s`                                                                                                                         |
| Project, workflow, memory lookup                   | reading configs by hand, `git rev-parse` guesses  | `where`, `project-for-path`, `project-memory`, `list-projects`                                                                     |
| Recall a past decision or gotcha                   | `rg` over the memory vault                        | `search-memories`                                                                                                                  |
| Rebuild the memory index                           | the search engine's own CLI                       | `reindex-memories`                                                                                                                 |
| Drain notes a session left unpublished             | `git status` over the vault, by hand              | `memory-residue`                                                                                                                   |
| Reload the data-source gateway after a config edit | editing the config and restarting the container   | `reload-datasources`                                                                                                               |
| Wait a fixed duration                              | `sleep 30`                                        | `wait`                                                                                                                             |
| Session budget                                     | estimating from the transcript                    | `session-usage`                                                                                                                    |
| Create a work-item root                            | `mkdir` a `memory/work/todo/<date>-<slug>`        | `work-item-create`                                                                                                                 |
| Promote a work-item root to `active/`              | `mv memory/work/todo/<root>` by hand              | `work-item-promote`                                                                                                                |
| Archive a finished work item                       | `mv` to `work/archive/…`, then `git branch -D`    | `work-item-archive`                                                                                                                |
| Map a PHP codebase's use-case flows                | tracing entry points by hand                      | `use-case-map`                                                                                                                     |
| Install or verify the `argocd` CLI                 | downloading the release by hand                   | `argocd-install`                                                                                                                   |
| Connect to Argo CD, or restart its server          | `kubectl port-forward`, `kubectl rollout restart` | `argocd-start`, `argocd-restart`                                                                                                   |
| Check a completion marker                          | reading the marker table by eye                   | `agent-communication`                                                                                                              |
| Diagnose the server's own memory                   | `kill -USR2`, `--inspect`                         | `heap-snapshot`                                                                                                                    |

## Throwaway containers

A container started for debugging or verification — a manual `docker run` of an image to probe
something — is a throwaway. It is removed as soon as its purpose is served; wrap-up
(`devbot:reconcile-work`) is the last resort for what a session left behind, not the cleanup plan.
A container left running holds host ports and is mistaken for deployed work.

- **`--rm` for a one-shot run.** A `docker run --rm …` that runs to completion and exits is
  already gone.
- **Label a detached one when you start it** — `--label com.devbot.throwaway=true
--label com.devbot.root_session=${DEV_BOT_ROOT_SESSION_ID:-$DEV_BOT_SESSION_ID}` — so wrap-up can
  tell it apart from a real service and knows the session that owns it: a subagent's own session
  id is a child, and the root names the primary's session. Issue the labelled `docker run` on the
  bash channel — a PTY inherits neither variable, so the label would be empty.
- **Remove it once its evidence is gathered** — `docker rm -f <name>` — and say what you removed.
- **Never remove a container you did not start** — a compose service, a pod's sidecar, or another
  session's labelled container. Report it instead.

## Targeting another project

Do not prefix a command with `cd <checkout> &&` to reach a sibling project or worktree:
`devbot tool` resolves from the install, and the MCP server's cwd is fixed at start, so an
argument is the only channel that reaches another project.

- **GitHub tools take the repository**: `gh-pr-watch owner/repo#N` (or `--repo owner/repo`),
  `gh-deploy-watch --repo owner/repo`. `gh-pr-open`'s `--repo` only names the pull request's
  repository — its `--cwd` selects the checkout.
- **Every path flag takes a directory or a registered project name** (`.devbot.global.jsonc`
  `projects`, by last folder name): `git-report`, `git-commit`, `git-force-push`,
  `gh-pr-open --cwd`, `memory-residue`, `search --cwd`, `docker-exec --path`,
  `codebase-index` tools `--project`, `reload-datasources --project`,
  `search-memories --project`, `reindex-memories --project`, `use-case-map --project-root`,
  `project-for-path <path>`, `project-memory <path>`, `where <path>`, `lint-k8s <path>`,
  `forensics <repo>`. An unknown or ambiguous name fails loudly; a worktree is not
  registered, so pass its path.
- Use `cd` (or the tool's `workdir`) only when the tool has no such flag.

## Keep the output visible

The user watches the tool's output; you read the tool result. Both are lost when the command's output is redirected or piped away.

- **Never end a long command with `| tail`, `| head`, `> file`, or `2>&1 | tail`.** A pipe to `tail` buffers everything until the process exits, so nothing streams; if the command then times out or moves to the background, the result is empty and the v2 TUI shows _No captured output. Output redirected to files is not shown here._ Filter with a dedicated search tool afterwards, never with a pipe that hides the run.
- **Let the tool truncate.** The v2 `shell` tool returns a preview and saves the full result to a file automatically — manual filtering is unnecessary.
- **Pass an explicit `timeout` for known-long work (milliseconds).** The v2 `shell` tool's foreground timeout defaults to **120000 ms (2 minutes)**; when it expires the command moves to the background and the result carries only an output-file path. A test suite or build deserves a generous value (e.g. `timeout: 900000`) or `timeout: 0` to disable it.
- **Use `background: true` when the work should outlive the turn** — dev server, watch mode, a very long suite. It returns immediately and notifies you on completion; end your turn and read the output then. Do not poll.
- **Use the tool's `workdir` instead of `cd <path> &&`.** It keeps the command line readable and the working directory explicit.

```text
# Bad — buffers the whole run, then exceeds the 120s foreground timeout:
cd /repo && make test 2>&1 | tail -60

# Good — streams, is truncated for you, and gets a realistic timeout:
shell(command: "make test", workdir: "/repo", timeout: 600000)
```

## Choosing the channel

| Situation                                                                  | opencode v1                                               | opencode v2 / claudecode                                  |
| -------------------------------------------------------------------------- | --------------------------------------------------------- | --------------------------------------------------------- |
| Quick, deterministic, no tool covers it (`ls`, `mv`, `chmod`, `mkdir`)     | `bash` tool                                               | `shell` tool                                              |
| May outlive the tool's timeout — test suites, builds, migrations, installs | PTY                                                       | `shell` with an explicit `timeout`                        |
| Prompts for input — REPL, interactive auth, a script that calls `read`     | PTY                                                       | not supported; use a terminal the user drives             |
| Output must be watched while it runs — dev server, watch mode              | PTY                                                       | `shell` with `background: true`                           |
| Waiting on a GitHub run or a pull request                                  | `gh-deploy-watch` / `gh-pr-watch` on a `notifyOnExit` PTY | `gh-deploy-watch` / `gh-pr-watch` with `background: true` |

The distinction is **time, not command length**. A one-liner that runs for ten minutes is a long-running command; a long command line that returns instantly is not.

## Running in a PTY (opencode v1)

- `pty_spawn` starts the session; pass `notifyOnExit` instead of polling for completion.
- Read output with `pty_read` (`offset` / `limit` / `pattern`) — no need to wait for the process to finish.
- `pty_kill` the session when done, or it lingers in the PTY monitor.

### PTY is top-level only

The `pty_*` tools are available to the **primary agent only**; a `task` subagent runs in a child session and the harness blocks them there. A subagent must run a long command with the `bash` tool and an explicit `timeout` (milliseconds) — the parent is already waiting on the task, so blocking there is correct. Reason: `task` returns the moment a subagent's turn ends, so a subagent that pauses on a `notifyOnExit` PTY never surfaces its continuation to the parent (the child does resume on `<pty_exited>`, but its later turns are not delivered to the `task` caller).

### MUST NOT

- **Never redirect a PTY command's output** (`>`, `2>&1`, `| tee`). The PTY _is_ the output channel; redirection hides the run from the user's PTY web UI, which shows exactly what the terminal receives and nothing that was redirected away.
- **Never background it with `&`** — the PTY is already the session.

### MUST

- **`pty_spawn` execs the command directly, without a shell — wrap yourself in one when you need shell syntax.** `pty_spawn(command: "make", args: ["test", "</dev/null"])` hands `make` the literal argument `</dev/null`; the redirect never happens. Spawn a shell instead: `pty_spawn(command: "bash", args: ["-c", "make test </dev/null"])`.
- **Wire stdin from `/dev/null` for commands that expect a non-interactive shell.** A PTY makes stdin a tty, so a command that branches on `[ -t 0 ]` or prompts blocks forever waiting for input that never comes. Redirecting _stdin_ is right; redirecting _stdout_ is what hides the run.
- **Do not redirect stdin when the command needs a TTY.** `docker compose exec`/`run` with `-it` and a `make up` that attaches to a TTY-enabled container fail with "stdin is not a terminal" when stdin is `/dev/null`. Omit the redirect for those, or pass `-T` to compose. The no-input rule applies to commands that branch on interactivity, not to commands that require a terminal.

## Waiting for a duration

When something must be verified after a fixed delay — a deploy settling, a CI run finishing, a cache entry expiring — do not block a tool call with `sleep` and do not poll in a loop.

- **A GitHub run or a pull request — use the tool built for it.** `gh-deploy-watch` waits on a GitHub
  Actions run and `gh-pr-watch` on a pull request: a review arriving, or `--until green` for the merge
  gate. Both belong to the `github` module, so use them when it is installed; both answer by exit
  code, both are also exposed by the `devbot-tools` MCP server under the same names, and both belong
  on the long-running channel. Never assemble `gh run watch`, `gh pr checks` or a `sleep N; gh …` loop
  yourself — that is the loop these tools replace, and a hand-rolled one reports the wrong thing: it
  cannot name the failing check, cannot ignore a guard that is red by design, and answers a timeout
  the same way as a result.
- **A plain duration — use the `wait` tool, not a raw `sleep`.** `devbot tool wait --title "<what>"
[--message "<why>"] --duration 5m` waits that long, prints when it started, how long it will wait
  and how much is left to stderr, and prints one wake-up line naming the title, the message and the
  time waited. Also the `devbot-tools` tool `wait`; `--duration` accepts `30s`/`5m`/`1h`/seconds and
  is capped at 1h. Run it on the long-running channel so its exit notification wakes you.
- **opencode v1:** spawn a PTY running the `wait` tool with `notifyOnExit: true`, then end your turn. The `<pty_exited>` notification wakes you; run the verification then. Kill the session with `pty_kill(id, cleanup: true)` once it has woken you. `devbot` is a bash script on `PATH`, so the no-shell spawn rule above is satisfied without a wrapper.
- **opencode v2:** run the `wait` tool with `background: true` (or a long `timeout`) and end your turn; the completion notification wakes you.
- **claudecode:** run the `wait` tool with its background execution and end your turn.

End the turn with `[WAITING_FOR_PTY]` only when one of those asynchronous waits actually started; a blocking call continues in the same turn. Its precondition and the no-PTY cases are in `devbot:agent-communication`, and the module's idle hook re-validates the marker with `--require-wait`.

## Gotchas

- **A TTY-enabled container is the `/dev/null` exception.** `make up` and `docker compose exec -it` need a terminal; redirecting stdin there turns a working command into an error.
- **Commit through bash, never a PTY.** The post-commit hooks (memory capture, graph indexing) are wired to the bash tool's after-hook — a commit run in a PTY silently skips them. `git commit` is quick, so bash is the right channel anyway.
- **PTY sessions do not inherit `DEV_BOT_SESSION_ID`.** The session environment is injected into the bash tool only; a tool that reports the session id (e.g. the grade-tools skill) must run through bash.
- **A PTY session outlives the tool call.** Nothing stops it when the turn ends — kill it explicitly.
- **`notifyOnExit` only wakes the top-level session.** A subagent that ends its turn on a PTY is not resumed into the parent's `task` call — see "PTY is top-level only" above.
- **A backgrounded shell command hides its output too.** The result carries an output-file path, not the text; read that file only when you actually need the details, and never start a second copy while the first runs.
