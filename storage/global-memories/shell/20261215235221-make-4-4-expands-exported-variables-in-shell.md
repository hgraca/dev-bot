---
date: 2026-12-15
keywords: ["shell", "make", "makefile", "export", "shell-function"]
aliases: ["make 4.4 shell export expansion", "exported variable expanded in $(shell)"]
trigger-on: ["makefile-shell-export", "make-4-4-exported-vars"]
---

## GNU make 4.4 expands every exported variable for each $(shell) call

In GNU make 4.4, variables marked exported are passed to commands started by `$(shell ...)`, and make expands every exported recursive variable while building that environment. A recursive command-line variable whose value contains make syntax — such as `$(shell touch /tmp/x)` — is therefore evaluated during an unrelated `$(shell ...)` earlier in the makefile, even if its own assignment is later frozen with `override VAR := $(value VAR)`. Freeze command-line variables to simple values before the first `$(shell ...)` call:

```make
$(foreach v,$(filter-out .%,$(.VARIABLES)),$(if $(filter command line,$(origin $(v))),$(eval override $(v) := $$(value $(v)))))
```

Guard any test that runs a child `make` from inside a parent `make` recipe by clearing inherited exported variables (`env -i PATH="$PATH" ...`), since the parent now exports every variable from included env files.
