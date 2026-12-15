---
name: review-ui-checks
description: "Review checks: render sites, view state and accessibility."
---

# Ui Checks

Read when the diff changes what a user sees.

Numbered 1..7 within this file. Report a finding with the check's
own text, not its number, because numbers differ between slices.

1. **Asynchronous state is judged by its settled, authoritative value** — when a change polls or waits on state produced by another party (a server session, a job, a deployed build):

- Apply the answer every time it is read, in both directions. A loop that only applies "now absent" keeps the previous state on screen when the answer flips back, and reports completion that did not happen.
- Key cleanup to the thing being cleaned, not to unrelated state: closing a spawned window once "the session is gone" leaves it open when a session reappears, and closing it before its work lands aborts the work.
- Place an assertion that something did not change **after** the operation settles, and assert the whole observable surface it could touch — every control, not only the one the test happened to name. Read at the moment the operation starts, it passes whether or not the operation later moves what it claims to hold.
- WARNING; BLOCKER when the polled state or the "unchanged" assertion is the only evidence for the behaviour.

2. **A second write path reproduces the first path's side effects** — when a mutation is added beside an established one (a switch that patches directly next to a form that submits, a bulk action beside a single-row action):

- Enumerate what the established path does after a successful write — success callbacks, cache or derived-state invalidation, dependent-view refresh, audit trail, notifications — and verify the new path does the same, or states why not.
- Check the user-visible consequence, not the code shape: a view that keeps showing pre-write state until a manual reload is the symptom, and it is worst when it now shows the opposite of what was saved.
- WARNING; BLOCKER when the stale view contradicts the write.

3. **Every render site of a switched value honours the switch** — when a setting turns a value on or off:

- Locate every place the value is printed, not only the one the change touched: the same fact is commonly repeated on a second surface, in a summary line, or inside a generated link's query parameters.
- Verify each site reads the same flag. A guard applied to one of three render sites is a half-applied switch, and the leak is usually the one nobody looked at.
- Decide explicitly which sites the flag governs and which belong to the data itself rather than the display (an event's location inside a calendar link is the event's, not the page's), and record that decision where the guard is written.
- WARNING; BLOCKER when a value the switch was meant to silence still appears.

4. **Generated controls carry distinct accessible names** — when a list of controls is rendered from data (switches, buttons, links, per-row actions):

- Verify each control's accessible name includes its row's subject. A repeated label — "Shown", "Edit", "Remove" — renders a list that reads identically to a screen reader, and one a test cannot tell apart either.
- Check that a test asserts the name, not merely the control's presence.
- WARNING.

5. **State filled from a session is cleared when the session ends, and an answer in flight cannot repaint it** — when a change adds or extends a view, panel or cache populated from an authenticated session:

- Name what **clears** it: signing out, expiry, or a different person signing in. A view that is only ever written leaves the previous person's data on screen for the next one, which is a disclosure rather than a stale render.
- Ask what an **in-flight request** does after that boundary. Clearing the view is not enough when a request issued before the sign-out can still resolve afterwards and write the old data back; order the answers with a generation or sequence token, and drop the ones older than the newest ask.
- Read the guard as the reader will: a component that hides its content on a flag while its rendered values stay in the document is not cleared, and a server that keeps its own copy of the changed field keeps answering with the old value however the client paints it.
- WARNING; BLOCKER when the leftover state is another person's data, or the value the page confirms to the user contradicts what was just saved.

6. **Every exit path leaves the state its entry path set consistent** — when the change adds or alters an early return, an error path or a catch block in a stateful flow (a UI component, a job, a lock-guarded operation):

- Walk each exit path and confirm every flag the entry path sets is cleared or transitioned. A path that records the error and returns while leaving the pending flag set strands the consumer: a spinner that never stops, a lock never released, a job that never reports.
- Compare the paths against each other. When the success path clears a flag the failure paths must clear it too, and the asymmetry is the defect — invisible to a happy-path test. SKILL.md step 8 covers the opposite failure, a reset that fires too early.
- Require a case per exit path asserting the terminal state, not only the error value.
- WARNING; BLOCKER when the stranded flag blocks the next operation or hides the error.

7. **A new state overrides every layer the previous one painted** — when a change makes something disappear from a state (a fallback, an empty, error or paused state), the diff names one element while the rest keep painting:

- Enumerate by what paints, not by what was edited: the element the change names, the sibling media and overlaid elements it sits with, and the `::before` / `::after` grounds, scrims and pools behind it. Grep the stylesheet for the state's selector; never read only the hunk.
- A rule written for the old state travels into the new one: `color: transparent` carrying a clipped gradient leaves a blank glyph, a media element keeps painting its poster, a pseudo-element ground keeps tinting a surface it was never cut for. Each needs an explicit override in the new state, or a stated reason it does not paint there.
- Require a test that asserts the override **per state** — a sheet-parsing check that fails when one state is skipped — rather than one that reads only the selector the change touched. A state nobody pinned is the one that ships blank.
- WARNING; BLOCKER when an element is invisible, or its text unreadable, in the new state.

8. **A surface that composes a design system consumes its whole token contract, not only colour and type** — when a change is described as "on the design system" or imports shared tokens:

- Verify margins, padding, gaps and radius come from the token scale (a spacing token, a radius token), not hard-coded literals such as `3rem` or `1.25rem`. A page can match the palette and the type scale while its spacing still diverges — partly on-brand, with a seam a screenshot does not reveal.
- Read the tokens the change consumes against the contract's categories — spacing and radius included — not only the ones the diff happens to name.
- WARNING.
