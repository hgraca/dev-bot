---
date: 2026-12-02
keywords: ["external-modules", "sparse-checkout", "aliases", "vendor"]
---

# One sparse checkout must materialize every alias's paths

`src/tools/external-modules/up.sh` groups entries by clone and passes every co-tenant's
`paths` map into `_install_one_module` as `alias_paths` (the `sparse_maps` array). `init.sh`
did not: it called `_install_one_module` with its own entry's `paths_json` only, and skipped
the install entirely when `src_dir` already existed.

The consequence is silent and only appears on a fresh checkout: an umbrella that declares two
collections of one repository (`amplitude-analytics-skills` + `amplitude-engineering-skills`
over `amplitude/builder-skills`) gets a sparse checkout limited to whichever entry ran first.
The second entry then has no source to wire or mirror, so `devbot init` on a clean machine ships
only half the declared skills, and a later `devbot up` repairs it.

The rule: alias grouping is not an `up.sh` detail. Any caller that can trigger the first clone
must build the alias set the same way (`_external_module_alias_paths <name> <url> <own_paths>
<entries>` reuses `_normalize_remote_url` so ssh and https spellings of one remote match) and
pass it as the fifth argument. `up_tests.bats` had "a config edit materializes every co-tenant's
added paths" for the update path; the init path had no equivalent, which is why the gap survived.
