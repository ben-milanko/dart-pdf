# Store rating prompt, bundle languages, and task screenshots

## Rating prompt

`app/lib/rating_prompt.dart` wraps `in_app_review`. The rules:

- A "win" is a save that completed and had changes in it. Signing and redacting
  both end in one, so they count without hooks of their own: a redaction isn't
  finished until the file is written, and asking on "Apply" would interrupt
  someone before their work is safe.
- The third win asks, then nothing for 120 days. The stores apply their own
  limits on top and never report whether the sheet was shown, so the count
  restarts whether or not the user saw it.
- It waits 3 s after the save, and longer after a digital signature so the
  sheet can't cover the Undo toast. Undoing the signature cancels it.
- It is skipped when the tab has changed, the document is dirty again, a dialog
  is up, or the app is in the background. It is never tied to launch.
- iOS, Android and the Mac App Store build only. The DMG, Windows and Linux builds
  have no store sheet to show.

Neither store lets you test the live sheet from a debug build (iOS shows it but
does not submit; Play shows nothing outside a Play-installed build), so the tests
inject `isAvailable`/`requestReview` and cover the rules.

## Bundle languages

The App Store reads an app's languages from the bundle. Flutter keeps its strings
in Dart, so without `CFBundleLocalizations` the listing says English only.
`app/test/bundle_localizations_test.dart` compares both plists with
`AppLocalizations.supportedLocales`, so a new language can't be forgotten. The
iOS plist also had `NSCameraUsageDescription` twice; the last one won, so the
scanning reason was never shown. It is one string now.

## Screenshots

The scenes are tasks on made-up documents (`app/tool/screenshots_documents.dart`)
instead of the SDK's demo file. The harness edits through the open tab's own
controller, found by walking the tree for `PdfEditorView`, so what is captured is
what the app draws.

Things that went wrong on the way:

- A check mark drawn with ZapfDingbats is an empty box on a machine without the
  font. The tax form draws its tick as a path.
- Redacting the address while a transaction row still named the street made the
  shot an example of bad redaction. The row no longer names it.
- The floating toolbar covers the foot of the page in a short desktop window, which
  is where a lease is signed. `scrollOnWide` moves it into view.
- The Mac app opens at 800 x 600, so earlier shots were scaled up. The workflow now
  gives the capture build a 1280 x 800 window.

The hand-drawn red and yellow strokes the composer used to lay over the captures
are gone. The documents carry real markup now, and a stroke across a bank statement
reads as part of it.

The Android capture builds the app in debug, so it needs the same `onnxruntime`
compile SDK patch as `release-app.yml` (`:onnxruntime:checkDebugAarMetadata` fails
without it). `android_only` re-runs that job without queueing for a macOS runner.

The Digitally sign dialog says, before the email sign-in, that the address is saved in
the PDF and in Sigstore's permanent public log. Fulcio logs each certificate when it
issues it, not when the PDF is signed.

The caption font falls back per script, so the Linux job installs Noto: without it Hindi,
Thai, Chinese, Japanese and Korean captions are boxes, and the job still passes.
