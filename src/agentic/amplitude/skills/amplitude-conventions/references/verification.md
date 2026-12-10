# Checking that tracking works

1. **Development first**, on the deployed test site, with test records only. A developer's laptop produces local artefacts (dev-server reloads, odd device ids) that aren't real problems.
2. **Quick check per event:** `get_amp_taxonomy` with the `lastSeen` field. `query_amplitude_data` returns `EVENT_NOT_OBSERVED` for an event never ingested — drop it from the query and record it as "not arrived" rather than failing the whole query.
3. **Scripted walk-through:** a person follows numbered steps, one action each, noting record ids and times. Read their timeline with `get_amp_user_data`. Timelines are too large to read inline: save to a file and filter by record id (e.g. with `jq` on `.content[0].text` → `.timeline.events[]`).
4. **Check every property against the spec:** types, enum values, arrays as arrays, absent properties really absent, status rules. Balance check: one final visit-end per screen event, not counting `exitReason` = `status_change`; expect one `status_change` visit-end per confirmed status change.
5. **Keep a dated check log and one running list of open problems, split into front end, back end and product.** Move a problem to "Closed" only when a later run proves it fixed. Hand problems to developers as one list at the end, unless something blocks testing.
6. **After release:** check Production within 24 hours, then again a week later that no declared event has stopped arriving. Set a "stopped arriving" alert on the key screen event — an Amplitude write, so ask first.
