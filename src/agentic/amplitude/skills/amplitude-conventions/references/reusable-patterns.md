# Reusable events, properties and patterns

Proven on the Hotels Portal invoice page. To track another flow (bookings, requests, …), copy the pattern, change the surface name and the record's id property, and keep everything else — that way charts for different flows read the same way.

## Shared properties — one definition, on every event of a flow

| Property                                                            | Type                                   | Meaning                                                                                                                                       |
| ------------------------------------------------------------------- | -------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| `invoiceId`                                                         | text                                   | The record's id. Every event about a record carries it: Amplitude cannot join two ids, so the id must be on the event itself.                 |
| `actorSide`                                                         | `back_office` \| `customer` \| `hotel` | Who acts. `hotel` when the logged-in user is a hotel user; otherwise taken from the page address. Lets charts leave out people who only look. |
| `currentStatus`                                                     | status enum                            | The stored status.                                                                                                                            |
| `invoiceStage`                                                      | `draft` \| `submitted`                 | The data state, used instead of separate event names.                                                                                         |
| `hotelId`, `hotelName`, `airportCode`, `customerId`, `customerName` | number / text                          | Who the record belongs to.                                                                                                                    |
| `bookingCount`, `lineItemCount`, `assignedCount`, `unassignedCount` | number                                 | Size and progress of the record. Send them as they are **after** the change is saved.                                                         |

Hotels Portal status enum (as stored): `DRAFT`, `UNDER_REVIEW`, `READY_FOR_APPROVAL`, `APPROVED`, `DISPUTED_BY_<ORG>`, `DISPUTED_BY_CUSTOMER`, `REJECTED_BY_<ORG>`, `EXPORTED`.

## Time on a page — three events

| Event                             | Fires                                                                                                                                                                                             | Carries                                                                                          |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| `<Screen> <Surface>`              | Once per arrival, including in-app prev/next arrows without a page load. Never again on submit.                                                                                                   | Shared properties, entry source                                                                  |
| `<Signal> <Surface>: Visit ended` | Once on every way of leaving, sent on `pagehide` with a beacon so a closing tab still sends it; also at each confirmed status change on the page, with `exitReason` = `status_change` (see below) | `activeMinutes`, `idleMinutes`, `exitReason`                                                     |
| `<Signal> <Surface>: Activity`    | Every 5 active minutes                                                                                                                                                                            | Running totals `activeMinutesSoFar`, `idleMinutesSoFar`, so a crashed tab doesn't lose the visit |

Idle rules:

- Idle starts after 2 minutes without interaction, or the moment the page is hidden (other tab, window or app).
- Scrolling and typing count as interaction, but never send an event for them.
- A window `blur` while the page stays visible means the user is reading the embedded PDF: count it as active. Gaps under 5 seconds are menus and dropdowns, not reading.
- The 2 minutes before the idle timer runs out count as active.

Time per status: a status change the server confirms on the page **closes a time segment**. The visit-end event fires with `exitReason` = `status_change`, the minutes since the segment started and the status and stage _during_ that segment; the counters and the activity clock reset, and the visit goes on under the new status with no new screen event. The activity event reports the current segment. So minutes always count against the status they were spent in, even when one visit moves a record through several statuses. (Carrying the status from the start of the visit was tried first and booked a draft-then-review visit entirely to the draft.)

Time on task = the **sum** of active minutes over visit-ends, never wall-clock elapsed time. Time per status = that sum split by status. Count visits, and run the balance check (one final visit-end per screen event), without `exitReason` = `status_change`.

## Funnels come from the server

- `<Signal> Invoice: Status changed` (`previousStatus`, `newStatus`, `actorSide`, `isAutomatic`) is the one source for status funnels. The back end sends it the moment the status changes, from every code path that changes it, and only when it really changes.
- Don't count funnels from button clicks (they miss server-side paths) or from a scheduled job over a history table (ours hard-deleted the history with the record).
- `<Signal> Invoice: Deleted` stops deleted records silently dropping out of a funnel.
- Server events carry the actor on the event, with the same user id as the front end, and set an `insert_id` so retries aren't double-counted. A change with no person behind it gets `isAutomatic` = true.
- Automated tests must never send to a real project: stub the Amplitude client in tests.

## Front-end firing rules

- Fire action events **after the server confirms**, never on the click alone.
- Read a chosen value from app state, never from a button label (labels change on hover).
- Search fires once per search term when the results render — never per keystroke.
- One click = one event; guard against re-render duplicates.
- No events for scrolling, typing, expanding or collapsing sections — they only reset the idle timer.
- A "time to confirm" property (`timeToConfirmSeconds`) is sent only when the value was picked from a menu (`selectionMethod` = `menu`).
