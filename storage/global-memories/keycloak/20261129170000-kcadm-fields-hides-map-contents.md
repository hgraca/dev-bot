---
date: 2026-11-29
keywords: ["keycloak", "kcadm", "realm-attributes", "smtpServer"]
aliases: ["kcadm fields empty", "kcadm update nested object"]
---

## `kcadm get --fields` reports every nested map as `{}`

`kcadm get realms/<realm> --fields smtpServer` answers `"smtpServer" : { }` whether the realm has a configured SMTP server or not: the field filter does not descend into map-typed attributes. Read the whole representation (`kcadm get realms/<realm>`) and inspect it, or query a nested key, before concluding a value is unset. The same trap in reverse applies to writing: `kcadm update realms/<realm> -s smtpServer='{"host":"…","port":"1025","from":"…"}'` does parse the JSON and set the map, and `-s smtpServer='{}'` does clear one — both verified on Keycloak 26.8.2, where the read-back shows the object populated and then empty. Neither the `-s` form nor the clear is a no-op; only the `--fields` read lies.
