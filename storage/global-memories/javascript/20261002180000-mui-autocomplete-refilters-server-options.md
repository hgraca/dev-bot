---
date: 2026-10-02
keywords: ["mui", "autocomplete", "react", "server-side-search"]
trigger-on: ["mui-autocomplete-server-options", "autocomplete-client-filter"]
---

## An MUI `Autocomplete` re-filters server-supplied options in the browser by default

When an `Autocomplete`'s `options` come from a server search, MUI still applies its own client-side `filterOptions` unless you override it — and the default keeps only options whose label _contains the whole input string_. A server that matched loosely (token-wise, fuzzily, accent- or punctuation-insensitively) therefore has its answer silently discarded, and the field shows "No options" while the network response plainly contains the right row. It looks exactly like a broken backend, so the network tab is the only place the truth shows: the response is correct, the rendered list is not.

Fix: `filterOptions={options => options}` on any `Autocomplete` whose options are already filtered server-side. The second half of the trap is the search term: if the field is pre-filled from a record (an invoice's guest name, say) but the term state starts empty, the pre-filled value never reaches the server at all — so seed the term from the pre-filled value as well, or the options never contain it. Both halves were needed to fix an invoice line's Guest field on 2026-10-02, where the API had just been corrected and the UI silently undid it.
