---
date: 2026-12-04
keywords: ["shell", "mv", "symlink", "atomic-replace"]
aliases: ["mv into a symlinked directory", "replace a symlink with a file", "mv -T missing on macOS"]
trigger-on: ["atomic-file-replace", "symlinked-destination"]
---

## `mv` moves into a symlinked directory instead of replacing the link

`mv -f file link` where `link` is a symlink to a **directory** does not replace the link: it moves `file` _inside_ the target directory and leaves the link standing, so the write lands outside the directory you meant to publish into. `mv -f file link-to-a-file` does replace the link, which is why the trap only shows on the directory case. Reproduced with a planted `link -> /tmp`: the published file appeared as `/tmp/<file>` while the link stayed. GNU `mv -T` (`--no-target-directory`) disables the directory interpretation, but macOS' BSD `mv` has no `-T`, so a portable shell fix is `rm -f link` immediately before `mv` — accepting a short re-plant window — or publish in a language whose rename primitive never follows the destination: `os.replace(tmp, path)` is `rename(2)` and swaps the entry itself. Prefer the rename primitive where the code allows it.
