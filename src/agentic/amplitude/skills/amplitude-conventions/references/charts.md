# Charts: naming and query pitfalls

## Naming

Amplitude doesn't check chart names, so these rules live on review.

Shape: `Measure per grain — qualifier`, e.g. `Active minutes per invoice — draft to Ready for approval`.

- Name the question the chart answers, never the events it uses — events get deprecated and the title goes stale.
- Say whether it counts invoices or bookings, and events or unique users. Keep active minutes and elapsed days apart.
- Put the denominator, caveats and the date the event first fired in the description, so an empty early period reads as "not tracked yet", not zero.
- **Never a person's name** in a title or description; use a role or segment. A per-person chart turns a process metric into a performance review.
- No `[WIP]`, `FINAL`, `v2` or initials in titles; use the owner field and Amplitude's official flag. Every chart has an owner.
- Archive, don't delete, so old links keep working.

| Good                                                       | Why                                 |
| ---------------------------------------------------------- | ----------------------------------- |
| `Active minutes per invoice — draft to Ready for approval` | Unit, grain and stretch stated      |
| `Invoices ever disputed — share of all submitted`          | Grain and denominator in the name   |
| `Disputes raised — count of events, by hotel IATA`         | Says it counts events, not invoices |

| Bad                               | Problem                                          |
| --------------------------------- | ------------------------------------------------ |
| `Draft invoice with lines funnel` | Named after events that stopped firing           |
| `Dispute rate`                    | Three people would build it three different ways |
| `Invoice time FINAL v2`           | Status markers rot                               |

## Query pitfalls

- **Rolling date ranges only.** Old charts broke because they were frozen to absolute dates and hard-coded to one record and one user.
- **`value_avg` can be wrong.** One query returned 260.5 minutes with `vis` unset and 18.3 with `vis: "bar"`. Always cross-check an average against sum ÷ count before reporting it.
- **Group by the id property, not Page URL.** Page URL was unreliable: 88% of one submit event fired from the list page.
- Use `contains "/invoices/"` on `[Amplitude] Page Path`, not `glob match "/invoices/*"` — the glob silently missed nested paths.
- A screen→button time-to-convert funnel doesn't tie both steps to the same record and can pair a stale view with an unrelated submit. Use a property computed on the event, or the visit events.
- Don't build charts on events that are only `planned` or have only test traffic; wait for real Production traffic.
- Charts or labelled events that filter on the full Page URL break when a domain changes; filter on path.
