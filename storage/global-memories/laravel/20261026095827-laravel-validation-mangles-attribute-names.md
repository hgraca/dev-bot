---
date: 2026-10-26
keywords: ["laravel", "validation", "validator-attributes", "required-message"]
aliases: ["attribute name humanise", "the airport i a t a field is required", "Validator make attributes argument"]
trigger-on: ["laravel-validator-messages", "validator-attribute-names"]
---

## `Validator::make()` humanises attribute names, mangling non-identifier rule keys

Laravel renders the `:attribute` placeholder from the rule key, road-tested through `Str::snake()`. For any key that is not a plain identifier — spreadsheet column headers, names with spaces or parentheses, dotted keys — that produces noise rather than a name: `Str::snake('AirportIATA (REQUIRED)')` yields `airport_i_a_t_a( r_e_q_u_i_r_e_d)`, so the message reads "The airport i a t a( r e q u i r e d) field is required." The fix is the fourth argument of `Validator::make($data, $rules, $messages = [], $attributes = [])`: pass a `rule key => readable label` map and the placeholder renders exactly as written. Verified in hotels-api on `CreateRequestPreviewBatchCommandValidator` (PR #2725) — without the map, the 422 body named the missing column in a way a user could not act on.
