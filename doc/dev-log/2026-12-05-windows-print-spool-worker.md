# Windows print: spool off the UI thread, progress through the spool (#1377)

#1377: an 87-page direct print on Windows (Store 16.2.0) sat on "Rendering
page 86 of 87" and never finished or became dismissable. No reproducer.

## Why "86 of 87" is what a long spool looks like

The progress dialog counted sheets *prepared* in Dart. On the last sheet
`printDocumentPages` fired `(87, 87)`, `printPdfWithProgress` removed the
dialog, and the next call was `endJob`, which ran `NativePrinter::End`
synchronously on the platform thread. That covers CreateDC, ResetDC,
StartDoc, the GDI replay of all 87 sheets, EndDoc and DeleteDC. Flutter 3.50 on
Windows runs the UI isolate on the platform thread, so the frame that would
have shown the dialog closing was never drawn. The window showed the
previous frame, "86 of 87", for the whole spool, couldn't repaint and had
no way to cancel. Whether the reported job was slow or stuck in a driver
call, it would look exactly like this. The journal from #1353 tells which
stage; nothing in this report has one yet.

## What changed

**Native (`windows/native_print.{h,cpp}`)**

- `End(owner, done)` is asynchronous. On the platform thread it only takes
  ownership of the job and, on the legacy route, runs `PrintDlgEx` (modal to
  the window, so it stays there). Everything else moves to a detached worker
  (`Spool(Job*, PrintSpoolStatus*)`, static, never touches the
  `NativePrinter`): CreateDC on the direct route, ResetDC, StartDoc, every
  sheet, EndDoc and DeleteDC. The worker owns a `Job` (pages, DEVMODE, DC,
  error) and the moved `PrintJournal` (it gained move operations). It
  replies through the thread-safe `MethodResult` the same way the printer
  queries already did.
- `PrintSpoolStatus` is shared between the worker and the platform thread.
  It holds the stage (the journal mirrors every `Stage()` into it, even
  without registry access), `sheets`, `sent` (bumped after each EndPage),
  `cancel_requested` and `running`. `Cancel()` during a spool only sets the
  flag. The worker checks it before StartDoc and before every sheet, then
  AbortDocs, and an empty error reports a cancellation. A worker stuck inside
  a driver call can't be interrupted. `Begin` refuses a new job while
  `spooling()`, so a second job can't start next to a wedged one.
- New channel method `jobProgress` → `{running, stage, sent, sheets}`.
  `beginJob` advertises it with `spoolProgress: true`.
- The journal record gains `submitted=<unix ms>`. `started→submitted` is the
  app preparing sheets and `submitted→updated` is the Windows spool, which
  is the split the issue's triage asked for. `PrintJobTrace.submitted` parses
  it and `describe()` prints both durations.
- If no thread can be started, the spool runs inline (the old behaviour).
  `RPC_E_CHANGED_MODE` is accepted there because the platform thread is
  already STA.

**Dart**

- `printDocumentPages` / `printPdfBytes` take `onSending`
  (`PrintSpoolProgress{total, sent?, stalled}`) and `cancellation`
  (`PrintJobCancellation`, both in `print_job.dart`). `_spool` polls
  `jobProgress` every 250 ms while `endJob` is in flight, but only when the
  runner advertised it. The Linux runner and older Windows runners get one
  `sent: null` report. A job is `stalled` after 45 s without a change of
  stage or sheet.
- Cancelling while sheets are prepared stops before the next sheet and
  `cancelJob`s. Cancelling during the spool sends `cancelJob` and waits
  `cancelGrace` (5 s) for `endJob` to settle. A runner that doesn't settle
  in time is abandoned with `PlatformException(printNotRespondingCode)`,
  which the app shows as its existing "could not print" toast.
- `printPdfWithProgress` keeps the dialog through the spool on the direct
  route ("Sending page n of N to the printer…", plus a not-responding notice
  once stalled) and gives it a Cancel button. The system-dialog route still
  closes it before `endJob`, so it doesn't sit behind the Windows dialog.
- Fixed a latent race this exposed: when a job ended before the dialog's
  first frame, `finally` disposed the notifiers before the route built and
  removed itself. They are now released when the route's future completes
  (`removeRoute` completes it).

## Trade-offs / to verify on Windows

- Driver-owned UI shown during StartDoc on the direct route, such as
  Microsoft Print to PDF's "Save Print Output As" prompt, now comes from the
  worker thread with no owner window. Windows applies its foreground rules
  per process, so the prompt should still activate, but nobody has checked
  this on a Windows machine yet (the #1353 log flagged the same concern).
- On the legacy route the DC comes from `PrintDlgEx` (platform thread) and is
  used only on the worker afterwards. GDI DCs aren't thread-affine as long
  as only one thread uses them at a time.
- The C++ isn't compiled in this container (no Windows SDK). CI's
  `print-plugin-registration` windows job builds it and now also checks
  `jobProgress` between jobs, `spoolProgress` in `beginJob`, and that an
  empty `endJob` fails through the callback with a
  `state=failed;stage=submitted;…;submitted=` record.

## Next steps for #1377

- On the retest, if it stalls again, the dialog should now show which sheet
  the driver is on (or the not-responding notice) and Cancel should work.
  Developer tools → Printing shows the stage and the preparing/spooling
  split.
- If `stalled` fires on healthy but slow drivers, raise `stallAfter`. It only
  changes the wording; nothing is cancelled automatically.
