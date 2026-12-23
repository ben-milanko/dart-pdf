# Right-aligned form fields keep their reading order

`_regenerateVariableText` and `_regenerateListBox` (`form_editor.dart`)
resolved a field with `/Q 2` to `PdfTextDirection.rtl` before looking at the
text. `pdfVisualText` then reversed the run order of left-to-right values:
`Q1-1` drew as `1-Q1`, `1.25` as `25.1` and `12/03/2026` as `2026/03/12`.
`/V` was always right; only the generated appearance (and so the flattened
page) was wrong. Values with no neutral characters, such as `ABC`, are a
single run and looked fine.

`/Q` is placement only. Direction now comes from the caller's
`textDirection`, whose `auto` default picks RTL from the first strong
character, exactly as left and centred fields already did. The alignment
switch is unchanged, so an RTL value in a field without `/Q` still hugs the
right edge.

One behaviour to know about: a right-aligned value that mixes directions and
*starts* with a Latin letter now resolves to LTR under `auto`. Pass
`textDirection: PdfTextDirection.rtl` to force an RTL paragraph.

Appearances already saved in the wrong order are not repaired on open; they
are correct after the field is next filled or restyled.

Tests: `packages/pdf_document/test/form_right_alignment_test.dart`.
