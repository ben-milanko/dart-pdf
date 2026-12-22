# Moving page content froze dense sheets for two seconds

`PdfPageElements.serialize` rewrites a page's content stream after a move or a
delete by calling `ContentStreamSerializer.writeOperation` once per operation.
Each call built a `CosSerializer`, and each serializer allocates an 8 KB staging
buffer: about 0.9 GB of allocation for the 116,000 operations of
`diagram-dense-3p`. Auto-tagging had the same loop, and redaction uses the same
call.

`ContentOperationWriter` writes many operations through one buffer and flushes
only when it is full. `writeOperation` stays for single operations, with a
128-byte buffer. Output is byte-identical on page 1 of 19 `test_corpora/dartpdf`
files.

| `diagram-dense-3p` / `plan-set-16p` | Before | After |
|---|---|---|
| Rewrite alone, Dart VM | 245 / 72 ms | 65 / 23 ms |
| `editlat-plan` in Chrome: UI thread held per content move | 2578, 1905 / 712, 586 ms | 227, 353 / 108, 71 ms |
| Same, move to redrawn page | 3973, 2936 / 1244, 947 ms | 1327, 1645 / 654, 634 ms |

Chrome figures are medians within a run, one run in each order. Annotation edits
do not rewrite page content and are unchanged.
