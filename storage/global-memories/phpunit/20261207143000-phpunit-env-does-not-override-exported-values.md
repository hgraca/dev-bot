---
date: 2026-12-07
keywords: ["phpunit", "laravel", "env", "dotenv", "config"]
---

## phpunit.xml `<env>` cannot override an exported variable; `<server>` can

`<env name="X" value="false" force="true"/>` looks like it pins a config value for the whole suite, but it does not: PHPUnit's env handler writes only `putenv()` and `$_ENV`, never `$_SERVER`, and Laravel's phpdotenv adapter order is `[ServerConstAdapter, EnvConstAdapter]` — so a value exported by the shell lands in `$_SERVER` and wins, `force="true"` notwithstanding. A second trap sits in the same line: `value="false"` is parsed to the boolean `false`, so `putenv()` writes an empty string rather than `"false"`. Use `<server name="X" value="false"/>` instead — verified by exporting the variable and asserting `config()` still reported `false`. The comment in the file should say which directive was chosen and why, because the wrong one is silently useless rather than loud.
