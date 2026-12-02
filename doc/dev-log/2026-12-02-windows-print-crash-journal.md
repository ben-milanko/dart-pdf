# Windows print crash journal (#1353)

#1353: the Store build (16.2.0.57, Windows 11 Insider Beta 26320) died with
an access violation in `igd10um64xe.DLL` (Intel Iris Xe's D3D user-mode
driver) right after the print progress dialog reached the end. There was no
stack and no repro. This session adds the instrumentation the issue's triage
asked for, so a repeat says which stage was running. It does not fix the
crash: the cause is still unknown.

## Why "progress reached completion" points past rendering

`printPdfWithProgress` dismisses the progress dialog when the final
`onProgress` fires, after the last sheet's `printPageVector` and **before**
`endJob`. `endJob` then runs `NativePrinter::End` synchronously on the
platform thread: CreateDC/ResetDC, StartDoc, StartPage/replay/EndPage for
every sheet, EndDoc, DeleteDC. The window doesn't pump messages for that
whole spool. So a crash just after the dialog closed happened either in
the native spool or in the first frames after the dialog was removed, while
the platform thread was blocked. The journal tells those apart.

## The journal

`PrintJournal` (declared in `windows/native_print.h`, implemented in
`native_print.cpp`) writes a one-line record to
`HKCU\Software\dart_pdf_printing\<host exe>\Diagnostics\LastJob`. Each write
happens *before* the stage it names starts. A registry write reaches the
kernel hive when `RegSetValueEx` returns, so a process crash can't lose it.
It costs microseconds, a few writes per sheet.

Record: `v1;state=…;stage=…;page=…;pages=…;route=direct|systemDialog;
format=vector|raster;started=<unix ms>;updated=<unix ms>`. It holds no
document name, path, printer name or content, so it can go on a public issue.

Stages: `begin`, `configurePrinter`, `receiving` (page = sheets received,
so the app is lowering the next one), `submitted` (the `endJob` handoff),
`systemDialog`, `createDC`, `resetDC`, `startDoc`, per sheet `decodePage`
(raster) / `startPage` / `drawPage` / `endPage` (and `resetDC` on a paper
change), then `endDoc` or `abortDoc`, and `deleteDC`. `End` became a thin
wrapper that finishes the record as `printed` / `cancelled` / `failed` around
the old body, now `Spool`. `Cancel` finishes an in-process job as
`cancelled`, which covers the plugin destructor on a clean app exit.

Interruption detection: `state=active` is only left behind by a process
that died. `Start` copies such a record to `InterruptedJob` before
overwriting `LastJob`, so the evidence survives the user printing again.

Read-back: channel method `printJobDiagnostics` → `{last, interrupted,
active}`. The Dart side is `printJobDiagnostics()` / `PrintJobDiagnostics` /
`PrintJobTrace` (`lib/src/print_diagnostics.dart`, exported). It returns null
off Windows (MissingPluginException). `PrintJobDiagnostics.interrupted` is
`last` when that record is unfinished and no job is running in this process,
otherwise the preserved one. `PrintJobTrace.reachedNativeSubmission` splits
"app still preparing sheets" from "Windows print APIs running".

Surface: Developer tools (F12, available in release) gets a **Printing**
section on Windows (last job, interrupted job, Refresh), and the JSON export
gets a `printing` key. MSIX virtualizes the app's HKCU writes into the
package hive, so `reg query` from outside the app won't show them. Read them
in the app.

## Validation

Dart: `test/print_diagnostics_test.dart` (record parsing, interruption
semantics, null off Windows) and a Windows-platform widget test in
`app/test/devtools_panel_test.dart`. Native: this container has no Windows
SDK, so the C++ isn't compiled here. CI's `print-plugin-registration`
windows-latest job builds a fresh host and now also checks that a
begin/cancel cycle leaves `v1;state=cancelled;stage=receiving;…;
route=systemDialog;` with no document name in it.

## Next steps for #1353

- On a repeat, open Developer tools → Printing (or export the JSON) and post
  the interrupted record. A stage of `receiving` means the app's own sheet
  lowering, which uses dart:ui image decode on the GPU. `submitted` through
  `deleteDC` means the GDI spool; the sheet number and `startPage`/`drawPage`/
  `endPage` narrow it further. A record that finished as `printed` means the
  crash came after the job, in the app's next frames.
- If the spool is implicated, the candidate mitigation is running the direct
  route's `Spool` on a worker thread so the window keeps pumping. Not done
  here: it changes where driver-owned UI (Microsoft Print to PDF's save
  prompt) is parented, and it needs a Windows machine to verify.
- Unrelated but noticed: Flutter warns that `pdf_slug.frag` (multiple
  `return`s plus samplers) can fail to compile on Windows (flutter#190809).
  It's the experimental Slug glyph path (`StripPdfDevice.slugGlyphs`, off by
  default), so it isn't on the print path.
