---
date: 2026-12-04
keywords: ["php", "php-cs-fixer", "ordered_class_elements"]
aliases: ["public before private methods", "cs fixer test ordering"]
trigger-on: ["php-cs-fixer-ordered-class-elements"]
---

## `ordered_class_elements` puts public members before private ones

The fixer's `ordered_class_elements` rule orders by visibility before anything else, so a `private` helper placed above a `public` method fails the CS dry run — the usual cause being a new test method appended at the end of the file, below the existing private helpers. Append it after the last test and before the first private helper.

The failure message names the file and the rule but the diff is easy to misread as "move the private method down" when the real instruction is "move the new public method up"; both describe the same reorder, and applying the printed diff verbatim is the fastest safe fix. Worth checking locally with the project's own `cs` target before pushing — the dry run is what CI performs, so anything it reports is a guaranteed red build.
