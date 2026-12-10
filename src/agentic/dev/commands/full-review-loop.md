---
name: devbot:full-review-loop
description: Run the full review path unattended — local review, pull request, host review, squash — and stop at the publish
---

Run the complete review path for the current branch, from the local review to the publish, unattended.

Host: GitHub with GitHub Copilot as the remote reviewer — the shipped adapters (`devbot:gh-create-pr`
and `devbot:gh-review-loop`). On another host (GitLab, Bitbucket, …) the same steps apply with that
host's equivalents: the loop is `devbot:review-loop`'s, the mechanics are the host's. Never invent
another host's mechanics — ask.

## Unattended

Nobody is asked for a yes between the first step and the publish. Where a skill this command drives
waits for one, this command answers it:

| Skill                         | Its gate                                                         | This command answers                                        |
| ----------------------------- | ---------------------------------------------------------------- | ----------------------------------------------------------- |
| `devbot:software-development` | a check-in after every step, and the review gate that asks first | no check-ins; step 1 delegates the review unasked           |
| `devbot:git-fixup-commits`    | steps 5–6 — show the plan, then wait for it                      | print the plan, apply it, continue                          |
| `devbot:gh-create-pr`         | steps 3, 4 and 6                                                 | the defaults in step 4; step 5 requests and drives the loop |
| `devbot:review-loop`          | its Finish — the squash and the publish                          | steps 3 and 4 for the local run, 6 and 7 for the remote     |
| `devbot:gh-review-loop`       | a review effort other than Lite — change it, ask                 | record the level, continue, name it at step 7               |

Where a driven asset grants its exemption to `devbot:auto-dev` alone, these rows are what takes it
here — the table is the whole licence, not a general one. This run names `@reviewer` in step 1 and
takes `gh-create-pr`'s step 8 over at step 5 — the request and the loop are made there, not skipped —
so the `@code-reviewer` carve-out does not apply to it. The merge remains the user's either way; the
force-push is the `git-force-push` tool's when the project sets `workspace.allow_force_push`, and the
user's otherwise.

Printing the plan is not optional: it is the record of what was rewritten, and the only thing that
makes the two squashes reviewable after the fact. Say what happened as you go — plain statements in the
conversation, never a question.

Unattended is not a licence to guess. A decision this table does not cover stops the run instead of
being improvised — see [Stopping early](#stopping-early).

## Steps

1. **Local loop** — run `devbot:review-loop` with `@reviewer` as the reviewer: delegate the
   changeset against the default branch, with the intent and the plan. Drive its loop and Gate until
   a round introduces no new findings, then stop before its Finish — this command owns both squashes
   and the handover. This and step 5 are two runs of the same loop, not two different loops.
2. **Gate** — run the project's checks (`make lint` and `make test`, or the project's documented
   equivalents); they must be green before the squash.
3. **Squash** — squash the local fixups into their targets (`devbot:git-fixup-commits`): print the
   autosquash plan it shows, apply that plan with `GIT_SEQUENCE_EDITOR=:`, and carry on. The branch
   that gets pushed carries no `fixup` commit. On a branch that already has an upstream this squash
   rewrites published history: publish it now — with the `git-force-push` tool when the project sets
   `workspace.allow_force_push`, otherwise hand the force-push over in the form
   `devbot:git-fixup-commits` step 7 spells out — and continue at step 4 once it has landed — step 5's
   fixup push cannot fast-forward past the rewrite.
4. **Pull request** — open it with `devbot:gh-create-pr`, answering its questions here instead of in a
   round:
   - the local review is behind us — step 1 made it, so it is not offered again;
   - the **assignee is always `@me`**;
   - the state is ready for review, not draft;
   - the ticket is the session's resolved one, else the key in the branch name, else no prefix;
   - the Copilot review is **not** requested inside step 4 — this command declares the handover
     `devbot:gh-create-pr`'s skill defines, and step 5 runs the loop, so it runs once;

   State the plan in `devbot:gh-create-pr` step 6's own terms — base and head branch, title, body,
   ready or draft, assignee, whether the branch is pushed — and create the pull request in the same
   breath. Never assign it to anyone else, never open it as a draft. When the assignment did not
   register, retry once with `gh pr edit <url> --add-assignee @me`; if it still fails, report it and
   stop — the assignee is not optional, and the pull request is never recreated over it.

5. **Remote loop** — run `devbot:review-loop` with the host's reviewer adapter; on GitHub that is
   `devbot:gh-review-loop` (Copilot). Drive its loop and Gate until a round introduces no new
   findings and every required check is green with the pull request mergeable, then stop before its
   Finish: steps 6 and 7 are this command's.
6. **Squash again** — squash the remote loop's fixups into their targets the same way: print the
   autosquash plan, apply it with `GIT_SEQUENCE_EDITOR=:`, continue.
7. **Publish** — publish the squash: with the `git-force-push` tool when the project sets
   `workspace.allow_force_push`, otherwise give the user the exact `git -C <owner>
push --force-with-lease=<branch>:<expected-sha> origin <new-head>:<branch>` command, `<owner>` being
   the owning project (`devbot tool project-for-path <file>`). Either way, report the pull request's
   URL, the new head, and the review effort Copilot recorded in its review body
   (`**Review effort:**`) — that level is the one thing an unattended run cannot set for itself. The
   user merges; the squash keeps the checks green because it rewrites commits without changing the
   tree. Before reporting, run `devbot:git-fixup-commits`'s hand-back gate against the published head;
   when the user is still to publish the rewrite, the pull request is not ready — say so and give the
   command. Every run ends here — a branch whose step-3 squash was published already took this
   hand-over once, without a pull request to name.

When an **open** pull request already exists for the branch **and** the local loop and its squash are
done, start at step 5 — but only while `origin/<branch>` is absent or equal to the local head. An
unpublished squash leaves the remote head behind the history step 5 would push fixups onto: stop,
publish it (step 7), and resume at step 5 once it has landed. A remote head **ahead** of
the local one is neither state: stop and reconcile before the loop is entered, as
`devbot:git-fixup-commits` step 1 directs. A merged or closed pull request is not resumed — assess the
branch first, as `devbot:software-development` step 2 directs.

## Stopping early

Stop, report the state (branch, pull request, round, the item that blocks) and hand back — do not
improvise a way around any of these:

- a pull request that is `CONFLICTING` or `DIRTY` — a conflict is resolved by rewriting the branch, not
  by a fixup;
- a wait that expires after the one longer re-run `devbot:gh-review-loop` allows, on either leg — the
  review wait and the merge-state gate both answer `4`;
- a failing tool, an unreachable host, or an expired credential;
- a check that cannot be fixed without a decision only the user can make.

A productive round — new findings raised and answered — is progress, not a blocker. A state this list
does not name is a stop, not an improvisation; that is what separates it from the guess a run with
nobody watching must never make.

## Must not

- Do not merge, and never type a force-push: the guards module blocks it. The merge is the user's
  either way; the force-push goes through the `git-force-push` tool and the project's
  `workspace.allow_force_push` switch, never around them.
- Do not ask for the approval this run exists to remove: no round, no check-in and no pause to report
  a milestone between step 1 and the publish.
- Do not assign the pull request to anyone but `@me`.
- Do not skip the local loop — the remote reviewer is the second reader, not the first.
- Do not push the local loop's `fixup` commits: the first push carries none. The remote loop does
  push its fixups — that is how the reviewer sees them — and step 6 squashes them.
- Do not let `devbot:review-loop` finish a round: stop it before its Finish, so nothing is squashed
  or handed over twice.
