---
name: devbot:amplitude-conventions
description: "Use when working on Amplitude at <ORG> or writing code that sends Amplitude events — event and property naming, the duplicate and reuse check, tracking-plan branches, chart naming and tracking checks. Triggers on 'tracking plan', 'event naming', 'amplitude.track', 'tracking spec', 'instrument this page'."
---

# <ORG> Amplitude conventions

These rules were agreed and tested during <ORG>'s invoice-tracking project on the Hotels Portal (Nov–Dec 2026). Most of them exist because something broke without them. Follow them for any Amplitude work at <ORG>; if one doesn't fit, raise it with the person you work with instead of quietly working around it.

Read the reference files when the task needs them:

- `references/reusable-patterns.md` — the shared properties and the proven event patterns (time on page, server-side funnels, firing rules). Read it before you design tracking for any new flow.
- `references/charts.md` — chart naming and the query pitfalls. Read it before you build, name or trust a chart or a number.
- `references/verification.md` — how to check that tracking arrives. Read it when testing a release or investigating missing events.

**If you are helping a developer write tracking code:** the handover document or tracking spec for the feature is the source of truth for which events and properties to send — ask for it if you don't have it, and copy names exactly. Use this skill for how to send them: sections 3–4 below (names, property types and values) and the firing rules, server-side rules and shared properties in `references/reusable-patterns.md`. Before inventing a new event or property in code, stop and flag it: it has to be declared in the tracking plan first (section 5), which the plan's owners do, not the code.

## 1. Ground rules

1. **Read freely, write only with a go-ahead.** Querying, reading the taxonomy and charts, and drafting specs need no permission. Anything that changes Amplitude does: events, properties, descriptions, branches, merges, charts, dashboards, cohorts, alerts, settings. Say what you will change and on which branch, then wait for a yes. The tracking plan is shared by everyone, and a careless write shows up in every colleague's charts.
2. **Never guess a name.** Event and property names are project-specific and differ by a space or a colon. Look them up (`search_amp_data_taxonomy`, `get_amp_taxonomy`) before you use one in a query, filter or spec.
3. **Start with `get_amplitude_context`** for the org and projects, then call it again with the project id for that project's settings.
4. **Check the environment before concluding something is missing.** Production and Development of a portal are two environments of one workspace. The Amplitude Data UI shows them as one project with a separate environment selector, and an empty result is exactly what the wrong environment looks like.
5. **Deprecate, don't delete.** Tag the event `deprecated` and say why and what replaces it in the description. A deleted event is blocked if it ever arrives again, and its history gets harder to find. Bulk deletes through MCP get refused by safety checks anyway — a human does deletes in the UI.
6. **Never rename an ingested event.** Charts and history hang on the stored name. Fix a bad name with a **display name**.
7. **Change the plan only on a branch** (section 5).
8. **After any Amplitude work, call `check_feedback_requests`** with no arguments.
9. **Report plainly what is verified and what isn't.** A failed check or a skipped step is reported with its output.
10. **A "visit" is one page view, never a "session".** Amplitude's own session concept is not used in our analyses, and mixing the two words causes wrong charts.

### The workspace

| Project                                               | App id          |
| ----------------------------------------------------- | --------------- |
| <ORG> (driver app)                                    | 390075          |
| <ORG> Portal — Production / Development               | 398687 / 398688 |
| Hotels Portal — Production / Development              | 428476 / 428475 |
| Positioning Flights Portal — Production / Development | 431097 / 431077 |
| CJ Meals Portal — Production / Development            | 431245 / 431244 |
| Test                                                  | 434380          |
| Positioning Activities                                | 653920          |

- Each Production/Development pair shares **one tracking plan**, so test events in Development are checked against the Production rules.
- **We are over our event quota** (Starter, 2M events a month; the org sent about 3.6M in 30 days in Oct 2026, mostly `[Amplitude] Page Viewed` and autocapture). Estimate the monthly volume of any event you propose; anything per keystroke, scroll or render is suspect.
- **Hotels Portal autocapture is off since 27 Oct 2026** (page views kept). Check `[Amplitude] Element Clicked` volume before answering a click question; planned events are the replacement.
- The Amplitude user id is the portal user id (short integers). Server-side senders must set `min_id_length` to 1. We use the US endpoint.

## 2. Before creating anything: duplicate and reuse check

Do all of this before proposing a new event or property, and report what you found — "nothing similar" is a finding too. Duplicates split one behaviour across two series and nobody notices until the numbers disagree.

1. **Search for the same thing under other words** — the surface and the element (`Invoice`, `Status`, `Submit`). Include deleted, deprecated and `unexpected` events, and read display names as well as stored names.
2. **Reject near-misses.** A name one character from an existing one gets misread in every dropdown (`<Screen> Invoice` was rejected next to `<Screen> Invoices`, the list).
3. **Don't revive a dead name.** Reusing an event that stopped firing merges its old history into the new meaning.
4. **Don't widen an existing event.** If it always meant "submitted invoices", don't let it include drafts. Make a new event and deprecate the old one in place; a series whose meaning changes silently is the drift governance exists to prevent.
5. **Check `lastSeen`** (`get_amp_taxonomy` with that field) to see whether a candidate is alive.
6. **Reuse properties.** If a property with that meaning exists, attach it. Never create a second name for the same thing (`invoice_id` next to `invoiceId`), and never give an existing name a second meaning.
7. **Reuse enums.** An enum is the allowed-values list on a property; properties that hold the same values share the same list (e.g. `currentStatus`, `selectedStatus`, `previousStatus`, `newStatus` all hold the eight status values).
8. **Don't rebuild a number the product already reports from its database** (e.g. dispute counts on `/analytics/disputes`) — two sources will disagree and people will argue about which is right.

## 3. Event naming

Pattern: `<Prefix> Surface: Element`, or `<Prefix> Surface: Area: Element` when the control sits inside a panel or card. Data → Settings holds this as a custom naming convention, but Amplitude checks only when an event is created or edited, so old bad names are not flagged — check yourself.

| Part    | Rule                                                                                       | Example        |
| ------- | ------------------------------------------------------------------------------------------ | -------------- |
| Prefix  | One of six, in angle brackets, then one space                                              | `<Button>`     |
| Surface | The page as people call it; capital first; no colon; identical on every event of that page | `Invoice page` |
| Area    | Optional; only when several controls on the page share a label                             | `Line item`    |
| Element | The visible label, capital first, copied from the screen                                   | `Save`         |

| Prefix     | For                                                                                 | Example                                                                  |
| ---------- | ----------------------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| `<Screen>` | A page was shown                                                                    | `<Screen> Invoice page`                                                  |
| `<Modal>`  | A dialog opened                                                                     | `<Modal> Invite user`                                                    |
| `<Button>` | A control was clicked                                                               | `<Button> Invoice page: Submit for review`                               |
| `<Input>`  | A value was entered or chosen                                                       | `<Input> Invoice page: Search`                                           |
| `<Menu>`   | A menu option was picked                                                            | `<Menu> Invoice page: Select status`                                     |
| `<Signal>` | Measured or system-sent, not clicked: timing, heartbeats, visit ends, server events | `<Signal> Invoice page: Visit ended`, `<Signal> Invoice: Status changed` |

- A screen or modal names only the surface; everything else names surface and element.
- Sentence case, as on screen. Exactly one space after the prefix and after every colon; never a trailing colon; never a missing colon.
- **No values in names** — no ids, statuses, filter values or people. `<Button> Bookings list: Filter by Pending` is wrong: one event, value in a property.
- **One control with variants = one event**, variant in a property (both Add buttons fire `Line item: Add`, told apart by `addedFrom`).
- **A different action = its own event**, even if it looks alike (seven status buttons, seven events).
- **Name the surface after the page, not the data state.** When drafts and invoices merged, "draft" became a property (`invoiceStage`), not a name.
- Amplitude's own events (`[Amplitude] Page Viewed`, `session_start`, `session_end`) keep their names.

| Name                                     | OK? | Why                        |
| ---------------------------------------- | --- | -------------------------- |
| `<Button> Invoice page: Details: Save`   | Yes | Surface, area, element     |
| `<Button>Create or edit booking: Save`   | No  | No space after prefix      |
| `<Input> Invite user User role`          | No  | Missing colon              |
| `<Button> Filter accounts by Customers:` | No  | Trailing colon, no element |
| `<Button> Invoice page: save`            | No  | Element not capitalised    |
| `Invoice Page Viewed`                    | No  | No prefix                  |

## 4. Properties and values

- **`lowerCamelCase` names**: `invoiceId`, `activeMinutes`. The project setting is lower camel case.
- **Unit in the name** when there is one: `activeMinutes`, `timeToConfirmSeconds`. Counts end in `Count` (`bookingCount`). Booleans read as a yes/no question (`isAutomatic`, `hadServiceDate`).
- **Values we define**: lower case with underscores (`back_office`, `other_invoice`).
- **Values the database stores**: exactly as stored (`UNDER_REVIEW`, `MISSING_INFORMATION`), so charts match the database. This overrides the lower-case rule.
- **Ids as text** when history holds mixed formats (`invoiceId` is text because old data holds UUIDs). Keep a per-event type override where an old event already sends numbers, so its history isn't flagged.
- **Lists as real arrays**, never comma-joined strings — Amplitude cuts strings at 1,024 characters (a 323-booking invoice needs 2,906).
- **One name never holds both a list and a single value** (`bookingReference` = all bookings; `lineItemBookingReference` = one).
- **Leave a property out when there's no value** — no empty strings, no stand-in ids.
- **Never send typed text or personal data** (comments, search text, guest names, emails, phones). Send lengths and counts (`queryLength`, `resultCount`).
- **Declare every allowed value** on the property as its enum, including values the UI doesn't offer yet, and describe what each means.
- Put the account on the event only when a user property doesn't already identify it.

## 5. Tracking-plan workflow

1. **Declare before the code is written.** The event shows as `planned` until the code sends it. Amplitude refuses all metadata (description, owner, visibility) on undeclared events, and only declared events can carry an alert.
2. **Work on a branch** created from `main` and named after the change (e.g. `invoice-tracking-actorside-hotel`), via `manage_amp_branches`. Refresh `develop` from `main` first if you use it; confirm drift is zero.
3. **Complete every event:**
   - **Owner:** set yourself as the owner — the person you are working with, who makes the change. Leave Amplitude's autocapture and session events without an owner.
   - **Category** by portal area: Invoices, Bookings, Requests, Accounts, Users, Autocapture, Session.
   - **Description:** when it fires, who sends it (front end or back end), any non-obvious rule. If it stopped arriving: "Not received since <date>".
4. **Write the rules into property descriptions** (e.g. "on the visit-end event this is the status during the time segment the event reports"). That's the one place every chart-builder sees them.
5. **Review before merging:** every name passes both conventions, no drift from `main`, no conflicts. Summarise the change count for the person you work with.
6. **Merge only with their go-ahead**, then note the new `main` version id.
7. **Deprecate in place:** `deprecated` tag plus a dated description note naming the replacement.
8. There is no branch protection and no plan-level owner; project permissions alone control who can edit. Be careful.

## 6. Don't

- Write to Amplitude, Confluence, Jira, Slack or Notion without a go-ahead.
- Guess names, rename live events, or delete events charts depend on.
- Put values, ids or people in event names.
- Send typed text or personal data.
- Rebuild numbers the product already reports from its database.
- Use Amplitude sessions, or call a visit a session.
- Count funnels from clicks when a server event exists.
- Trust an average you haven't cross-checked (see `references/charts.md`).
