---
name: review-ui-checks
description: "Review checks: render sites, view state and accessibility."
---

# Ui Checks

Read when the diff changes what a user sees.

Numbered 1..14 within this file. Report a finding with the check's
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
- Treat a refused reload (`401`/`403`) as the same boundary: a fetch that fails on authority must clear the populated view and show the forbidden/expired state, not paint an error beside the already-rendered data. Pin it with a test that loses the session or permission mid-view and then triggers a reload.
- WARNING; BLOCKER when the leftover state is another person's data, or the value the page confirms to the user contradicts what was just saved.

6. **Every exit path leaves the state its entry path set consistent** — when the change adds or alters an early return, an error path or a catch block in a stateful flow (a UI component, a job, a lock-guarded operation):

- Walk each exit path and confirm every flag the entry path sets is cleared or transitioned. A path that records the error and returns while leaving the pending flag set strands the consumer: a spinner that never stops, a lock never released, a job that never reports.
- Compare the paths against each other. When the success path clears a flag the failure paths must clear it too, and the asymmetry is the defect — invisible to a happy-path test. SKILL.md step 8 covers the opposite failure, a reset that fires too early.
- A control that starts a request is disabled or guarded while that request is in flight: a second activation must not replay a credential the first one consumed, or overwrite the outcome it reported.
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

9. **A wrapping layout is allowed to wrap all the way down** — when the change places a wrapping navigation, list or control row beside another element:

- Check the row is constrained by its parent: a flex item aligned to an edge, or a shrink-to-fit wrapper, takes its content's max-content width, so a child's `flex-wrap` never engages and the row overflows the viewport. The row needs a width cap (`max-w-full`) and each wrapping child permission to shrink (`min-w-0`).
- Verify at narrow widths by measuring the document's scroll width against the viewport, not by reading the classes: an overflowing row can still leave `scrollWidth` at the viewport width while its content clips.
- WARNING; BLOCKER when a control or panel is pushed off-screen or unreachable at a supported viewport width.

10. **An overridden custom property keeps every consumer's shape and companion values** — when a change repoints another system's CSS variables or design tokens at its own values:

- Enumerate every consumer of each variable — not only declarations that read it as a colour: the same name is used in shorthand pairs (`scrollbar-color`, `shadow`), as a single background colour, and as comma-separated channel triplets in legacy `rgba(var(--x-rgb), …)` wrappers. A value with the wrong shape (two colours where one is expected, or a raw token triplet beside a derived/tinted colour) makes the consuming declaration invalid or paints a different colour.
- When a mapped value is derived rather than copied (a `color-mix` tint, a lightened/darkened state), derive its companion encodings from the same formula; a legacy channel triplet that still names the source token fragments the surface's appearance.
- Keep single-colour properties single and put multi-value syntax where it is consumed; verify the resolved values and computed styles on real components across every variant and mode, not only that the variable is declared.
- WARNING; BLOCKER when a themed control becomes unreadable or an overlay paints the wrong colour.

11. **Rewriting a host's mode attributes preserves its accessibility and supplementary states** — when a change replaces or normalises global state attributes or classes on a page it does not own (a theme mode, a colour scheme, a contrast or motion preference):

- Enumerate every value the server or host library can render on that element, not only the normal light/dark pair: high-contrast, forced-colours, dyslexia font, reduced motion and user/enforced theme overrides are separate values that select accessibility stylesheets or component rules.
- Preserve or explicitly translate each active state when writing the chosen mode; replacing the set with only `light`/`dark` silently disables accessibility themes for those users.
- Pin each preserved state with a test, and make the overridden token block beat every host stylesheet that sets values on the same element rather than deleting the host attributes wholesale.
- WARNING; BLOCKER when accessibility modes are disabled silently.

12. **A form's native submission path carries the same rules and protections as its script** — when a change adds or edits a form the browser can submit without the page script (scripting blocked, the module failed to load, an early Enter):

- Every rule enforced only in the submit handler is enforced again where the native request lands: a mismatched confirmation, a required field, a length bound. A client-side-only check is bypassed by the request the form itself can make.
- Give a native-capable form `method="post"` and an explicit `action`: a form without `method` defaults to GET and puts its fields in the URL, history and access logs.
- Exercise the direct request in a test (the route handler with the form body) as well as the scripted path.
- WARNING; BLOCKER when a credential can land in a URL or a client-only check guards a write.

13. **A confirmation states the outcome the response returned, not a constant promise** — when a mutation can return different outcomes (a new request, an existing request with its own deadline, a deferred or immediate effect):

- Branch the confirmation text on the response's fields instead of printing one fixed sentence. A page that always says "after 24 hours" when the server returned an existing pending request with an earlier deadline tells the user something false; show the deadline or status the server answered.
- Distinguish a freshly created outcome from an existing one in the response, and show the fresh-action wording only for the fresh case; the page must also not show the success promise when the response is an error or refusal.
- Require a test per response shape for the rendered wording.
- WARNING; BLOCKER when the user is shown a deadline or outcome that contradicts what is stored.

14. **Markup balances — a lenient template compiler accepts a stray closing tag** — when a change adds or edits a page or component template:

- Read the whole nesting of the element and check every closer matches its opener: a duplicated closing tag after a layout's content (with a script block between) can still compile or be skipped by a parser that tolerates stray tags, hiding a structurally wrong document.
- Check the same in tests: pin the template's structure (one closer, its position) rather than relying on the build to fail on invalid nesting.
- WARNING; BLOCKER when the stray tag ships a page that renders the wrong frame or content.
