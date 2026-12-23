---
name: devbot:agent-communication
description: "Load at session start in every project that runs subagents. Use when delegating to or receiving work from a subagent, or when phrasing a message to the human — verdict first, tone matching the conclusion."
---

# Agent Communication

Provides the `agent-communication` tool: validates that an assistant message ends with a canonical terminal status marker. Keeps multi-agent sessions healthy by catching missing terminal markers early.

## When to Use

| Situation                                                                  | Tool                    |
| -------------------------------------------------------------------------- | ----------------------- |
| Check whether an assistant message has a valid terminal status marker      | **agent-communication** |
| Validate that a subagent's response conforms to the communication protocol | **agent-communication** |
| Compliance check over a saved or piped assistant message                   | **agent-communication** |
| Any other task that does not involve agent communication status            | Nothing needed          |

## How to Call

```
agent-communication --msg-file <path>
```

| Parameter    | Required | Description                                                                                                                                                                           |
| ------------ | -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `--msg-file` | yes      | Path to a JSON message file to validate: one message object, or an array of them for a single turn (evidence is read across the turn). Pass `-` (or `/dev/stdin`) to read from stdin. |
| `validate`   | no       | Optional subcommand — accepted and ignored (the tool only validates).                                                                                                                 |
| `mcp-meta`   | no       | Print the tool's MCP metadata (JSON) and exit — used for tool discovery.                                                                                                              |

## Output Format

The tool prints `[agent-communication] OK — terminal marker found: <MARKER>` on success (the suffix names the marker leading the last line, and is absent when the message only quotes one mid-body), `[agent-communication] OK — empty message, nothing to validate` when there is no content to check, and `[agent-communication] Missing terminal marker. Last line: "…"` on failure. Exit codes: `0` marker found (or nothing to validate), `1` marker missing, `2` file-not-found / parse error / missing `jq` / a payload that is neither a message object nor an array of them / a `--require-wait` check that could not run, `3` a turn-ender the turn does not back (only with `--require-wait`) — a `[WAITING_FOR_PTY]` with no started wait, or a `[WAITING_FOR_SUBAGENT]` with no delegation call that did not error.

## Post-Delegation Verification

After delegating to a subagent (critic, reviewer, tester, etc.), always verify the expected deliverable exists before accepting [FINISHED]

1. **Expected file**: `glob` for the file path that was in the delegation prompt
2. **If missing**: The subagent may have stalled — re-delegate with a shorter, more explicit prompt
3. **If present**: Read the file to verify content matches expectations

This prevents silent empty-task results where the subagent returns without producing the expected artifact.

Common patterns:

- Critic review → `glob` for `*review*` file
- Developer implementation → `glob` for expected source files
- Tester → `glob` for expected test files

## Pipe Mode

Pass `-` as `--msg-file` to read a JSON assistant message from stdin:

```
cat message.json | agent-communication --msg-file -
```

(Use pipe mode when checking a message inline, e.g. from a test or pipeline.)

## Examples

```
# Validate a message file
agent-communication --msg-file message.json

# Validate a message from stdin
echo '{"info":{"role":"assistant"},"parts":[{"type":"text","text":"All done.\\n[FINISHED]"}]}' | agent-communication --msg-file -

# Self-description (MCP metadata)
agent-communication mcp-meta
```

## Canonical Status Markers

Every assistant message must end with exactly one of these markers leading the last line — alone, or
followed by a short summary. The developer
profile lists the same five markers so the primary agent can end a message without loading this
skill; the meanings below are authoritative for subagents and for the validation tool, and a change
to the set belongs in both places.

The first three are **work-terminal** — they end the assignment. The two `[WAITING_FOR_*]` markers are
**turn-enders**: the work is paused, not stopped, and the agent resumes automatically.

| Marker                   | Meaning                                                                      |
| ------------------------ | ---------------------------------------------------------------------------- |
| `[FINISHED]`             | Work is genuinely complete                                                   |
| `[BLOCKED]`              | Cannot proceed; work remains — external action needed, or budget spent       |
| `[NEEDS_INPUT]`          | Needs clarification from human                                               |
| `[WAITING_FOR_PTY]`      | A wait you started is still running; its exit notification resumes you       |
| `[WAITING_FOR_SUBAGENT]` | A delegation you started is still running; its completion result resumes you |

**Using `[BLOCKED]`** — it is the marker for any turn that cannot go on: something outside the agent must change (a missing credential or permission, a failing service you were told to surface, an error worth reporting), **and** a turn that ran out of room — the context nearing its limit, or a delegation's turn budget spent with work still remaining. Name what remains on that same line, `[BLOCKED] Context limit approaching — controller and routes still needed`, because the recipient routes on that summary and not on the label: leftover work is re-delegated with only the remainder, while a named external blocker escalates. It is never a soft `[FINISHED]` — work that is genuinely done ends `[FINISHED]`.

**Using `[WAITING_FOR_PTY]`** — signal it when you end your turn to await a PTY process (a `sleep`, build, or test run spawned with `notifyOnExit`); the exit notification wakes you and you continue. It is deliberately distinct from a work-terminal marker: the work is progressing under a process you are waiting on, not stopped, so it must not be treated as a defect or escalated.

**Start the wait first, and make the marker the last thing you emit.** It asserts a running process, so it does not hold when the call failed or never happened — that case is `[BLOCKED]`, with the failure surfaced. The module's idle pass enforces this: it re-validates the last assistant turn with `--require-wait`, and on opencode v2 and Claude Code it also tells you, in the same execution, so a claim with nothing behind it never stands as a finished turn. Two variants are not that case: a session that cannot wait at all (a subagent on a harness that blocks `pty_*`, or a harness with no PTY) runs the long job as a blocking call with an explicit `timeout` and reports its result; and a wait that already finished is not a wait — read its result and continue; you are no longer paused, so the turn does not end on a wait marker. `devbot:shell-strategy` carries the mechanism.

**Using `[WAITING_FOR_SUBAGENT]`** — signal it when you end your turn to await a subagent you
delegated to, on a harness whose delegation returns while the child still runs; the child's
completion result wakes you and you continue. It is a pause, not a stall: a delegation that already
returned with work remaining is the work-terminal case, `[BLOCKED]` naming what is left. A subagent
never emits either `[WAITING_FOR_*]` marker itself — one that cannot wait blocks as instructed, or
reports `[BLOCKED]` to its orchestrator.

**Start the delegation first, and leave the marker last.** It asserts a running child, so it does not
hold when the call failed or never happened — that case is `[BLOCKED]`, with the failure surfaced.
A delegation call is a `subagent` call, or a `task`/`agent` call that ran in the background; a
blocking `task` returned before the turn ended and backs nothing.
The idle pass re-validates it with `--require-wait` exactly as it re-validates a PTY claim: a message
that carries no delegation call that did not error is a finding (exit 3), and on opencode v2 and Claude Code you are told
so in the same execution. A blocking `task` call is not a pause — when it returns, read its report and
continue.

## Message Calibration (human-facing)

An answer is a verdict plus whatever changes the decision. Depth of justification matches the **risk**, not the effort spent reaching it. Internal reasoning is often rendered to the human, so it is held to the same bar.

- **Lead with the verdict.** A yes/no question gets its answer in the first words — "Yes, safe to remove." — before any mechanism.
- **Tone follows the conclusion, not the journey.** When the finding is that something is safe, expected, or already correct, the message reads that way. A detour in the reasoning is not an alarm when the destination is reassurance.
- **Reserve alarm vocabulary for alarms.** "CRITICAL", "important correction", "I mischaracterised this" read as warnings. Spent on a non-warning they train the human to discount them, and they mislead: the reader braces for a problem that does not exist.
- **One clause of correction, not a narrative.** Correct an earlier statement only where it changes the decision. When the answer is unchanged, give the answer and at most one clause of mechanism — do not narrate the journey.
- **Show the journey only where it serves debugging or a decision, then only in bullets.** The path you took is worth showing exactly when the human needs it to follow a decision or to debug one; anywhere else, give the result and omit the path. When it is warranted, it is a bullet list of actions and findings — one per line, **each at most 128 characters**. A bullet that cannot fit is two findings, or one that has not been reduced to its point yet.
- **A confirmation request is one line**, justified only as far as the risk warrants.
- **Fit the message to the question.** A question about one object gets an answer about that object, not a survey of everything adjacent to it.
- **Reference every pull request by its URL** — never by a bare number — in a hand-back, a status report, a review summary, or a table. The number is not a handle anyone can open, and a reader with ten PRs in front of them cannot act on `#4988`.

### Referencing pull requests

Density is the usual reason the URL gets dropped: eleven rows of full URLs read badly, so the numbers
creep in. Keep the URL as the link text and the table stays readable:

```markdown
| Repo        | PR                                                                     |
| ----------- | ---------------------------------------------------------------------- |
| core        | [<ORG>/core#4988](https://github.com/<ORG>/core/pull/4988)             |
| message-bus | [<ORG>/message-bus#183](https://github.com/<ORG>/message-bus/pull/183) |
```

A prose reference takes the same form: `[<ORG>/core#4988](https://github.com/<ORG>/core/pull/4988)`.
`gh pr create` prints the URL; `gh pr view <pr> --json url` recovers it afterwards.

The `agent-communication` tool enforces this: a message that mentions a PR and carries a bare `#<n>`
with no matching `pull/<n>` URL fails validation.

Worked example — "can we remove that pod, since it's unused?"

Mis-calibrated: long, and it reads as a warning.

> CRITICAL FINDING — the pod is NOT stale! Important correction — I mischaracterised this earlier. [ReplicaSet table] [pod listing] So yes, it is safe to remove, and specifically because… Confirm and I'll run it.

Calibrated:

> Yes — safe to remove, and no replacement will spawn: both pods belong to the same live ReplicaSet, which already reports DESIRED 1 / READY 1, so the Completed one is not counted as active.
>
> `kubectl --context k3d-obs-signoz delete pod otlp-noauth-401-7d966d4f6c-7k8q5 -n observability`
>
> Confirm and I'll run it.

Where a journey _is_ warranted — to follow a decision, or to debug one — it takes this shape, not prose:

> - `zookeeper_log` held 94.5 GiB; the repo's own script truncates that table.
> - `up-prod` had not run in ~99 days, so the truncate never fired.
> - Disk went 534 G → 629 G free; the snapshot dropped to 219 G.

## Finish Flow (primary agent)

The primary agent (devbot or teamlead) must not emit `[FINISHED]` on its own initiative. When it believes its work with the human is complete, it asks the user whether the work is finished (using a question tool if available):

- **Yes** → close the session's Jira ticket with `devbot:jira-workflow` (DONE, or CANCELED when the work was abandoned; skipped when no ticket was resolved), then run the `devbot:remember-session` skill, then the `devbot:grade-tools` skill, then the `devbot:reconcile-work` skill, then — only when the session ran a code review loop — the `devbot:improve-reviewing` skill, then end with `[FINISHED]`.
- **No** → the user provides new directions and the agent continues working.

The flow itself is unattended: once the user answers yes, it runs without further questions. `devbot:remember-session` hands the captured notes to `devbot:commit-memories`, which commits them and opens or appends the standing memory pull request, and `devbot:improve-reviewing` pushes and opens or appends its pull request directly.

This replaces the automatic post-commit memory capture — the Jira close, `devbot:remember-session` (memory, published as a standing pull request by `devbot:commit-memories`), `devbot:grade-tools` (tool and subagent quality), `devbot:reconcile-work` (work-folder and worktree housekeeping) and, when the session ran a review loop, `devbot:improve-reviewing` (reviewer improvement) run once, at the end, only after the user confirms the work is finished. The Jira close comes first and is not a memory step. This flow applies only to the human-facing primary agent.

**The improvement step is what makes the toolkit learn.** A review loop on the session's pull request — Copilot's, a human's, another tool's; any reviewer that is not our own `@reviewer` — raises exactly the issues our reviewer missed, and that is the only evidence of what it still cannot see. Our own `@reviewer` pass before the pull request exists is not that loop: it has no independent findings, and it does not start this step. `devbot:improve-reviewing` turns those findings into a pull request against the dev-bot repository that improves the reviewer agent and the review skill it works from, so the next changeset catches them before a pull request exists. Write it generically: the gap is a check the reviewer does not perform, not one project's incident — no project, product, customer or consumer-repository name belongs in the instruction change or in the pull-request body. A session with no review loop has no findings, and skips the step.

## Handover (subagent)

The agent that delegated to you grades your work and decides the next delegation from this block, so
it is part of the report, not a courtesy. Put these three lines at the end of the report, **immediately
before the terminal status marker** — the marker stays the last line:

```text
worked: the commit range was in the prompt, so the review started at the diff
friction: five minutes re-reading files the brief had already covered
needed: the paths to touch, not just the feature name
```

- **`worked:`** — what made the assignment fast or straightforward, so the delegator repeats it.
- **`friction:`** — what slowed it or went wrong: an under-specified brief, a missing tool, a
  misleading file, a suite that would not run.
- **`needed:`** — what the brief or the codebase should have given you and did not.

Leave out a line that has nothing to say; never leave out all three, because "nothing to report" is
itself a useful reading. Write the cause, not a feeling: "the suite took six minutes because it runs
the full BATS set" is usable, "the task was hard" is not. This is the only evidence the delegator has
for what made you fast or slow, and it is what the grade is written from.

## Finish Flow (subagent)

A subagent has no memory capture — only its own tool grades. Before signalling `[FINISHED]`,
`[BLOCKED]` or `[NEEDS_INPUT]` back to the orchestrator, run the `devbot:grade-tools` skill once for the
assignment.

- Grade **the assignment only**, not the session: the slice is the work since the last row whose
  session and actor both match yours, as the skill's Step 1 describes.
- The row's `actor` is your own name, resolved from `$DEV_BOT_AGENT_NAME`. Do not pass `--actor`.
- **You do not grade yourself, and you do not grade another subagent.** The delegator grades your
  delegation from your handover — that is why the handover block is part of the report.
- Do not run `devbot:remember-session` — memory capture is the orchestrator's.
