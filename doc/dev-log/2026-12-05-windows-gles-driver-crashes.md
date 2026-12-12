# Windows GPU-driver and engine crashes during print/OCR (#1353, #1368, #1369)

Three Store crashes from one Surface (Intel Iris Xe, driver 32.0.101.7085,
DartPDF 16.2.0 build 57, Flutter 3.50.0), none with a stack:

- #1353 - access violation in `igd10um64xe.DLL` +0x49226 at the end of a print.
- #1368 - access violation in `igd10um64xe.DLL` +0x291DF, action unknown.
- #1369 - `0xC0000409` in `flutter_windows.dll` +0xF9A4C9 during OCR.

## What the signatures say

- **The engine build is recoverable.** `flutter_windows.dll`'s PE timestamp
  in the WER report (`0x6AF20ABF`) is byte-equal to the 3.50.0 engine's
  (`371f7720…`) published `windows-x64-release/windows-x64-flutter.zip`, and
  that zip ships `flutter_windows.dll.pdb`. ANGLE, Skia/Impeller, the Dart VM
  and the CRT are all statically linked into that DLL, so one PDB symbolizes
  the whole native side:
  `llvm-symbolizer --obj=flutter_windows.dll --relative-address 0xF9A4C9`.
- **#1369 is a deliberate abort, not corruption.** +0xF9A4C9 is the static
  UCRT's `abort()` (`minkernel\crts\ucrt\src\appcrt\startup\abort.cpp:77`);
  WER parameter 10 = 7 is `FAST_FAIL_FATAL_APP_EXIT`. The *caller* (an
  engine/ANGLE check, a Dart VM fatal) is only in the local dump's stack.
- **Windows renders with Impeller GLES, not Skia.** flutter#188140 (June 2026)
  made Impeller the Windows default; 3.50 runs it as OpenGLES (SDF) over
  ANGLE's Direct3D 11 backend. `igd10um64xe` is Intel's D3D11 user-mode
  driver, so the two AVs are Flutter's own GPU work, not the GDI print spool
  (`native_print.cpp` is pure GDI). `flutter_gpu` already declines GLES.

## The upstream bugs that match

- **flutter#196618** (fix #196897, cherry-picked to **3.50.2** as #196991):
  since ANGLE moved EGL calls to a per-display lock, the raster thread's
  present and the IO thread's texture upload can run on ANGLE's D3D11
  immediate context at once. It "corrupts driver state and crashes the app".
  The repro is images decoded/uploaded while frames present - what print
  lowering (decode every image while the progress dialog animates) and OCR
  (rasterize page after page under the progress chip) both do.
- **flutter#195927** (master only, not in a 3.50 release): Impeller GLES
  reads back an IO-owned image (`owning_context() != kRaster`, i.e. anything
  from `image_decoder_impeller`) **on the IO thread**, concurrently with raster
  use; deadlocks on some drivers. Upstream moved all GLES readbacks to the
  raster thread.
- flutter#197275 (master only): deferred GLES texture uploads could read a
  freed HostBuffer when no context was current. Not reachable from app code.

## Changes

- **Flutter 3.50.0 → 3.50.2** everywhere the toolchain is pinned (`.fvmrc`,
  every workflow incl. `release-app.yml`/`release-windows-store.yml`, the
  session hook, docs). The engine's `egl::Manager::EnableMultithreadProtection`
  sets `ID3D10Multithread::SetMultithreadProtected(TRUE)` on ANGLE's device.
  3.50.2 changes no SDK-pinned package (only `flutter_tools`), so
  `pubspec.lock` is untouched; package/app minimums stay `>=3.50.0`.
- **`readImagePixels`** (`dart_pdf_editor/lib/src/image_readback.dart`): on
  Windows/Linux (native), an engine-decoded image is drawn 1:1
  (`BlendMode.src`, no filtering) into a picture and `Picture.toImage`'d -
  raster-owned - before `toByteData`, so the readback runs on the raster
  thread like upstream's fix. Used for the IO-owned readbacks:
  `_decodeVectorPrintImages` (print lowering, #1353), the decoder's
  /SMask-/Decode-/color-key post-processing and the engine-codec DCT soft-mask
  readback (both on the OCR raster path, #1369), and the reflow image share.
  Page-raster readbacks (OCR's `OcrImage.fromUiImage`, exports, caches) are
  already raster-owned and unchanged. `debugReadbackThroughRasterCopy`
  forces either path in tests.
- **`tool/check_design_imports.dart`**: 3.50.2 cherry-picks flutter#197319,
  so gen-l10n in a package that depends on `material_ui` now writes
  `import 'package:material_ui/material_ui.dart' show
  GlobalMaterialLocalizations;` instead of importing `flutter_localizations`
  (no opt-out). The checker treats that exact delegate import in `lib/l10n/`
  as the same allowed edge as the old one; any other name from those
  libraries is still a design import. Both forms pass, so the checked-in
  3.50.0-generated files and CI's regenerated ones agree.

Cost: one extra raster-thread blit per *decode-time* readback (results are
cached) and per print image. Neither perf harness can see it - the web sets
the flag false and the VM sweep has no `dart:ui` - and Windows has no harness.

Validation: `image_readback_test` (copy is byte-identical for premultiplied
and straight RGBA incl. alpha 0/1/64/128; platform gating),
`vector_print_ui_test` (VPR1 stream identical through either path),
`image_decoder_test` (JPEG /Decode + color key identical). Image/print/reflow
suites: 144 pass. Not validated on Windows hardware.

## Open

- Nothing here proves these were the causes; the reports have no stacks.
  Confirm with the reporter on a 3.50.2 build (print the same job; OCR the
  same file). If it recurs, open the local dump in WinDbg with the PDB from
  the matching engine zip (`.sympath+` its folder) and post only the symbol
  names of the faulting thread; the print journal (#1366) says which print
  stage was running.
- If a GLES crash survives 3.50.2, the remaining lever is
  `FlutterDesktopEngineProperties.impeller_switch = DisabledImpeller` (Skia on
  ANGLE; still compiled into 3.50) in `app/windows/runner/main.cpp`.

## Windows OCR follow-up (#1369)

The on-device job opens a private PDF snapshot. A pass over all pages used
to fill the viewer's shared decoded-image cache with textures keyed to that
snapshot. The open tab and the OCR result have separate COS objects, so neither
can reuse those entries. Windows OCR now decodes without the shared cache,
retaining the same resolution, masks and page geometry. A repeated image
on different OCR pages may cost another decode.

To check an interruption, let the app recover the saved job and look for
`Resuming interrupted Windows OCR` in Developer tools → Log. The saved
marker distinguishes processing (including the saved phase and completed
page count), applying text to the current tab, and opening a separate
result. Opening includes the wait for the replacement tab snapshot to be
acknowledged. The marker contains only a fixed stage name and is removed
with the job. An unacknowledged result can also follow an ordinary close.
There is no evidence here of the precise frame or the native caller.

Keep the dump private. For the original build, match the DLL and PDB as
above and inspect the callers above the abort frame on the faulting thread.
For later builds, use their own engine symbols and compare the event time
with the user's account of the action. Share only the stage, build and
symbol names. The full developer log and JSON export can include document
names and other private information.
