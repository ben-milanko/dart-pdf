# iOS file reads that could end the app

An App Store review of 15.0.0 says the app often crashes, with no steps, device
or file, and there are no crash logs. These are causes found by reading the
code. Nothing ties either of them to that report.

## A failed ranged read aborted the app

`SceneDelegate.readRange` used `FileHandle.seek(toFileOffset:)` and
`readData(ofLength:)`. Both raise an Objective-C exception on an I/O error,
which Swift can't catch. The picker opens the original file through its File
Provider, so a provider that fails partway (offline, evicted, signed out) raised
one. macOS had the same crash and moved to `FileRangeReader` (#645); iOS did
not. It now compiles the same source file, referenced from
`app/macos/Runner/`. A failed read reaches Dart as `read_failed`.

`app/tool/test_file_range_reader.swift` shows the old call ending a child
process with a signal, and the new one throwing. It runs in the iOS build
workflow, which is the one that compiles this app for iOS.

## Files from other apps were read on the main thread

`LSSupportsOpeningDocumentsInPlace` is on, so "Open in DartPDF" can hand over an
iCloud placeholder that downloads on first read. That read ran inside
`scene(_:willConnectTo:)`, and iOS ends an app that takes too long to launch.
Reads now run on their own queue, like the macOS runner's.

Files that arrive before Dart calls `getInitialFile` wait in `pending`.
Previously they were pushed as soon as the channel existed, and a channel
buffers one message, so opening several files on a cold start could lose some.

## Not changed

- The file is still read whole, and a failure is still silent. Handing Dart a
  bookmark token, as Android does with its Uri, would give it a loading tab and
  an error message.
- App Store Connect's few counted crashes are all on macOS. The macOS runner
  was read through as well and nothing certain turned up.
