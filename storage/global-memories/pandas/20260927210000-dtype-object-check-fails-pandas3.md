---
date: 2026-09-27
keywords: ["pandas", "dtype", "data-quality", "validation"]
trigger-on: ["pandas-dtype-check", "pandas-data-quality-validation"]
---

## `df[col].dtype == object` is always False for text columns in pandas 3.x

pandas 3.0 gives text columns a dedicated `str` dtype, so a guard written as `if data["Target"].dtype == object:` silently evaluates to `False` and the whole block never runs. This bites hardest in data-quality checks: the notebook kept executing, printed a findings table, and simply omitted one of the eight findings, so the bug was invisible in the output and only surfaced because the same code was run locally on a different pandas version than Colab's. Write dtype checks value-based rather than type-based — `if set(data[col].astype(str).unique()) != {"0", "1"}:` works on both 2.x and 3.x. The same trap applies to `select_dtypes(include="object")`, which returns nothing for string columns on pandas 3; prefer an explicit list of the column names you actually mean, and use `include=np.number` when you want numeric columns. General lesson: never branch on a concrete dtype value in a check that is supposed to detect bad values, because the dtype is an implementation detail that shifts between versions.
