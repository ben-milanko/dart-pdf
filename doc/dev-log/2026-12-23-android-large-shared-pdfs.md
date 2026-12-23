# Large PDFs opened from another Android app

A store review said large PDFs almost never open. Opening one through "Open
with" or a share read the whole file with `readBytes()` on the main thread
(`IncomingPdfHandler`), so it had to fit in the Java heap, which is as small as
128 MB on some tablets whatever the device's RAM. `OutOfMemoryError` is not an
`Exception`, so the handler's catch missed it and the app closed. Any other
read failure returned silently and nothing appeared at all.

## What changed

- `IncomingPdfHandler` no longer reads anything. It hands Dart the `content://`
  Uri as a `token`, like the in-app picker does. The temporary grant lasts as
  long as the activity.
- `EditorScreen._openMobileReference` is the picker's open path, now shared:
  loading tab, seekability probe, then ranged reads (seekable) or a whole read.
- Whole reads on Android go through `copyToPrivateFile` (`PrivateCopy.kt`): the
  runner copies the stream to `cacheDir/opening/` 256 KB at a time and Dart
  reads and deletes the copy (`readMobileReferenceWhole`). Dart's heap is not
  under the Java limit. If the copy fails, ranged reads are tried before giving
  up, which covers a device without room for the copy.
- That also fixes picks from providers that only stream. They were drained with
  `readRange`, whose `lseek` a pipe refuses, so by the code they could not open.
- Failures show in the tab: `editorOpenUnreadable`, or `editorOpenNoSpace` for
  a full device. The runner's own text is only logged, because it can contain
  the other app's file address.

## Worth knowing

- The token is never a save destination. The tab gets no `originUri`, so Save
  shares a copy as before, and Recent files uses the private snapshot.
- Android replays the launch intent when the app returns from recent apps
  (`FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY`), possibly after the grant has gone.
  Those are marked `replayed` and fail quietly; session restore reopens the
  document anyway.
- Still whole-file in the Java heap: `writeUri` (saving in place into a picked
  file) and `readUri` for scans.
- Not reproduced on a device. The Dart side is covered with the channels mocked
  (`android_incoming_open_test.dart`), the runner by Robolectric
  (`IncomingPdfHandlerTest.kt`, which includes a provider that only streams).
