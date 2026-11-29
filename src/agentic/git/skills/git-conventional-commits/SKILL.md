---
name: devbot:git-conventional-commits
description: "Use when writing or reviewing a commit message. Triggers on 'what type is this', 'scope', 'breaking change', 'how should I word this commit'."
---

# Conventional Commits

The `<type>(<scope>): <description>` taxonomy for commit messages — it makes history scannable and
can drive automated versioning and changelogs. The message skeleton and the body format live in
`devbot:git-commits`; this skill defines the types, the scope rules, and the footers.

## Types

| Type       | Use for                                                                                                                                                | Version impact |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ | -------------- |
| `feat`     | New feature for the user (adds new behaviour)                                                                                                          | MINOR          |
| `fix`      | Bug fix for the user — a defect that is already on the default branch (see [A correction on a branch](#a-correction-on-a-branch-is-a-fixup-not-a-fix)) | PATCH          |
| `docs`     | Documentation only                                                                                                                                     | —              |
| `style`    | Formatting, whitespace, semicolons; no code meaning change                                                                                             | —              |
| `refactor` | Restructuring that neither fixes a bug nor adds a feature (changes code without changing behaviour)                                                    | —              |
| `perf`     | Performance improvement                                                                                                                                | PATCH          |
| `test`     | Adding or correcting tests                                                                                                                             | —              |
| `build`    | Build system or external dependencies                                                                                                                  | —              |
| `ci`       | CI configuration and scripts                                                                                                                           | —              |
| `chore`    | Anything else not touching src or tests                                                                                                                | —              |
| `revert`   | Reverts a previous commit                                                                                                                              | —              |

Anything marked with an exclamation mark or carrying a `BREAKING CHANGE:` footer is MAJOR regardless of type.

## A correction on a branch is a fixup, not a `fix`

`fix` is the type for a defect a user meets in the shipped code — a commit that lands on the default
branch, or would be the first commit to fix it there. It is **not** the type for repairing a commit
that is still on its own branch: that history has not shipped, and a loose `fix(scope): …` on top of
it makes the branch carry two commits where it should carry one.

The decision, before writing any message:

| The commit you are correcting…                     | Do this                                                  |
| -------------------------------------------------- | -------------------------------------------------------- |
| is on the default branch (or merged to it)         | a normal commit — `fix(scope): …` if it fixes behaviour  |
| is unique to the current branch, merged or not     | `git commit --fixup=<sha>` — a fixup against that commit |
| does not exist yet (the work is the change itself) | the type of the change — `feat`, `refactor`, `test`, …   |

A fixup is not a `fix`: it carries no type of its own, it is folded into its target before the
branch merges, and it never reaches the default branch. A branch that grows a trail of `fix(scope):`
commits during review is the symptom this rule exists to prevent — each of those corrections belongs
against the commit it corrects, and the squash that follows is the same squash either way.

Creating a fixup is always safe, including on a pushed branch and on one whose pull request is open;
only the later squash rewrites anything. The mechanics — the exact target, the autosquash, and the
force-push handoff — are `devbot:git-fixup-commits`'s.

Choose the type by the _user-visible effect_, not the size of the diff. A one-character change that fixes wrong behaviour is `fix`; a 500-line reorganization that changes nothing observable is `refactor`.

## Scope

The scope names the part of the codebase affected — a module, package, or subsystem. Keep it a single lowercase noun and stay consistent with existing history:

```bash
git log --format='%s' -50 | sed -n 's/^[a-z]*(\([^)]*\)).*/\1/p' | sort | uniq -c | sort -rn
```

That lists the scopes already in use, which matters more than any external convention. Omit the scope when a change is genuinely global or when the repo doesn't use scopes.

```
feat(auth): add OAuth2 support
fix(api): handle null response from /users
docs(readme): add installation instructions
refactor(utils): extract date formatting
test(cart): add checkout flow tests
```

## Footers

Footers go last, one per line, as `Token: value`:

```
Refs: #142
Reviewed-by: Alex Kim
Co-authored-by: Sam Patel <sam@example.com>
BREAKING CHANGE: config.timeout is now milliseconds, not seconds
```

Many hosts auto-close issues from `Closes: #142` or `Fixes: #142`. Check the project's convention before relying on it.

## Breaking changes

Two ways to mark one, and they can be combined:

```
feat(api)!: require auth token on all endpoints
```

```
feat(api): require auth token on all endpoints

BREAKING CHANGE: unauthenticated requests now return 401 instead of
falling back to the anonymous role. Callers must send Authorization.
```

The exclamation mark is the scannable signal; the footer is where the migration path goes. For anything a downstream consumer must act on, write the footer — the mark alone tells them something broke but not what to do.

## Checking a message against project history

Before writing, match what the repo already does:

```bash
git log --format='%s' -30                    # existing subject style
git log --format='%s' -200 | sed -n 's/^\([a-z]*\)[(:!].*/\1/p' \
  | sort | uniq -c | sort -rn                # types in use
ls .commitlintrc* commitlint.config.* 2>/dev/null   # enforced rules, if any
cat .gitmessage 2>/dev/null                  # project template
```

If the repo has a commitlint config, it is authoritative over this skill — read it and follow it.
If the history plainly doesn't use Conventional Commits, match the local style instead of imposing this one;
mention the option rather than silently switching formats.

## Ticket IDs

Some projects prefix the subject with a ticket ID instead of the conventional type — e.g. `POS-666: add user authentication`.
When a task carries a ticket ID, use it as the subject prefix; when there is no ticket, use plain Conventional Commits.
Check existing history to confirm the repo's ticket-prefix format before assuming one.
