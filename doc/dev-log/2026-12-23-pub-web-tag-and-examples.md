# Web tag, package examples and topics

`dart_pdf_editor` lost its Web tag on pub.dev when `retained_scene.dart` gained
a direct `dart:isolate` import for the overprint re-record. The web build kept
working, because dart2js accepts the import, so nothing in CI noticed. pub.dev's
analysis (pana) walks the import graph instead and drops the tag at the first
VM-only library.

- The page walk is now in `overprint_rerecord_worker.dart`, with `_native`
  (isolate) and `_stub` (inline) halves, as signature validation does it. Only
  the GPU backend asks for a re-record and it is inert on the web, so the stub
  exists for completeness.
- `test/web_import_graph_test.dart` walks every web-capable package's public
  libraries the way pana does and fails on `dart:io`, `dart:isolate` or
  `dart:ffi`. A new web-capable package has to be added to its list.
- Each new `example/main.dart` has a smoke test in its package. The examples
  build their page with `PdfBlankDocument` and `stampPage`, so they need no
  asset.
- pub.dev allows five topics. `pdf_document` gave up `annotations` (which
  `dart_pdf_editor` still lists) for `merge` and `compress`.
