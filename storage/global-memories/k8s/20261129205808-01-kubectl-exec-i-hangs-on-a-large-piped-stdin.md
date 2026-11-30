---
date: 2026-11-29
keywords: ["k8s", "kubectl", "exec", "restore", "pg_dumpall"]
aliases: ["kubectl cp", "exec -i hangs", "piped stdin restore"]
---

## `kubectl exec -i` hangs when the payload is large

Piping a file into `kubectl exec -i -- psql ...` hangs once the remote process stops reading — a failed restore, an early exit, a `ON_ERROR_STOP` abort. The exec does not return, so the failure looks like a slow restore rather than a broken one, and a timeout wrapper is the only thing that ends it.

Stage the file into the pod and read it there instead: `kubectl cp <local> <pod>:/tmp/x` then `kubectl exec -- <tool> -f /tmp/x`. Two further traps in the same shape: `kubectl cp` takes `<pod>:<path>` and **not** `<statefulset>/<name>:/<path>` (resolve the pod name with `-l <label> -o jsonpath='{.items[0].metadata.name}'`), and anything you interpolate into a `sh -c` string inside `exec` passes through JSON, shell and awk quoting — a pattern can silently match nothing. Filter or transform the file on the host, then copy the result in.
