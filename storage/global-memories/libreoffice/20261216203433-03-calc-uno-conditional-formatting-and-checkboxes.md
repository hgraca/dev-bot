---
date: 2026-12-16
keywords: ["libreoffice", "ods", "uno", "conditional-formatting"]
---

## LibreOffice Calc UNO conditional formatting and checkboxes

When writing an ODS through UNO or XML: a range's `ConditionalFormat` formulas are anchored at cell A1, not at the range's top-left cell, so a range starting on row 2 needs `$B1=…` (not `$B2=…`) or every colour is off by one row; Calc stores the rules as `calcext:conditional-formats` plus `<style:map>` on the cell style, and they survive a LibreOffice re-save. Checkboxes are form controls (`com.sun.star.form.component.CheckBox`) bound to a cell through `CellValueBinding` with a `BoundCell` NamedValue; `.uno:SetAnchorToCell` only works on a fresh visible document — on a loaded or hidden document it leaves the shape page-anchored, so move the `<draw:control>` element inside its `<table:table-cell>` in `content.xml` with `svg:x="0in" svg:y="0in"`, and set the checkbox `DefaultState` from the cell value.
