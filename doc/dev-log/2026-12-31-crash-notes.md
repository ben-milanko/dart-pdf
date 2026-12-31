# Crash notes

Without an HTTPS `CRASH_NOTES_URL`, no capture starts. A `CrashSource`
returns at most one validated note from the previous run. It carries the
original app version and build, stop reason and frames. The same parser,
consent dialog and response handling serve each platform.

Windows keeps one small note in application support. The exception filter
writes only a prevalidated header,
the exception code and up to 32 module-relative offsets. The platform thread
reserves stack for the filter. An exception still goes to the previous filter
or continues through Windows reporting.

Fail-fast exits can skip the filter. With no file, a worker looks for the
latest Application Error 1000 for the GUI executable since the last check.
It projects only EventData positions 1, 2, 4, 7 and 8. The version and build
come from the event. Windows and graphics information describe the next
launch and may have changed. The first check only establishes a time boundary.

On macOS, iOS and iPadOS the shared runner subscribes to MetricKit. A
diagnostic can arrive after startup. The newest usable crashing stack stays
local until a prompt opportunity, with a delivery checkpoint to ignore repeats.
The diagnostic supplies the app version, build and OS. Graphics and distribution
describe the receiving installation. See [symbol lookup](../../tool/README.md)
for text-segment offsets and dSYMs.

Android records the innermost uncaught Java or Kotlin exception class and
frame locations before chaining to the system handler. Native crashes need
API 31 or later. Dart reads the crashing thread from a bounded, in-memory
ApplicationExitInfo tombstone and skips unrelated fields. The previous
launch supplies the version, build and OS across an upgrade.

Linux snapshots executable segments at installation and once more after
startup. The signal handler writes the interrupted frame before a bounded
frame-pointer walk. Missing frame pointers or restricted access to
`/proc/self/mem` can leave just one frame. The platform thread gets an
alternate stack if needed. Other threads can use their own alternate stacks.
Signals owned by the Dart VM or Flutter are left alone and may yield no note.

A browser cannot report a killed tab. The deferred web app instead chains
the existing Dart and Flutter error handlers and records only the first
non-silent error of a session. Only script basenames and line and column
numbers survive from the stack. An error without a usable frame leaves no
note. The browser stores the note locally and asks at most once in seven
days, even after Escape. Fetch omits credentials and referrer.

After session recovery the primary window offers the validated text. Send
posts those UTF-8 bytes once. Escape leaves the file, and a transient error
leaves the choice open. The last 50 answered fingerprints stay local.

For a preview, run `flutter run -d windows -t tool/crash_note_preview.dart
--dart-define=LOCALE=ar --dart-define=DARK=true` from the app directory.
The preview has no transport. To resolve frames, pipe them to
`python3 tool/crash_note_lines.py FOLDER` with the exact build's binaries
and matching PDB files together in that folder. Unresolved frames pass through.
