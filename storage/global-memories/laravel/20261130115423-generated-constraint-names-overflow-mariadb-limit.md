---
date: 2026-11-30
keywords: ["laravel", "mariadb", "migration", "foreign-key"]
trigger-on: ["laravel-migration-constraint-names"]
---

## Laravel's generated constraint names overflow MariaDB's 64-character limit

A table whose name is long — `finance_invoice_contract_check_resolutions` is 42 characters — makes
every generated constraint name too long: `{table}_{column}_foreign` comes out at 70 and 68, and
`{table}_{c1}_{c2}_{c3}_unique` at 76. MariaDB rejects anything over 64 with
`SQLSTATE[42000] ... 1059 Identifier name ... is too long`, and the migration fails mid-DDL: MySQL DDL
is not transactional, so the table is left created without its foreign keys and re-running the
migration then fails on "table exists".

Name both kinds explicitly, with short prefixes the way the sibling tables do:

```php
$table->unique(['invoice_id', 'booking_id', 'type'], 'ficr_flag_unique');
$table->foreign('resolved_by_user_id', 'ficr_resolved_by_user_id_foreign')
    ->references('id')->on('users');
```

The failure only appears at DDL time, never in review or static analysis, and a fresh `migrate:fresh`
is the only honest check. Apply it to every constraint on a long-named table, not just the one that
failed first.
