# macOS render-stall diagnostics (#1346)

A docked MacBook running the multi-window release build froze after a day of
monitor hotplug and sleep/wake cycles. All threads were parked, there were no
CVDisplayLink threads, and Dart still answered channel calls, but nothing
painted. Moving the window to another display (which makes the engine rebuild
its display link) **did not** bring it back. So the first theory, a dead
CVDisplayLink, is unconfirmed. From outside the process, "the scheduler never
asked for a frame" and "it asked and the engine dropped the request" look the
same. This change makes the next occurrence tell the two apart. It does not
attempt a fix.

## What is logged

Everything goes to the unified log under subsystem `dev.milanko.dartpdf`,
category `render`, with `privacy: .public`. Without that, release builds
redact every dynamic value as `<private>`. Each snapshot is also appended to
`~/Library/Logs/DartPDF/render-diagnostics.log` inside the sandbox container
(2 MB, one rotation), which survives a force quit.

- **Display events** (`app/macos/Runner/RenderDiagnostics.swift`):
  CoreGraphics reconfiguration callbacks (add/remove/enabled/disabled/setMain/
  ...; a bare `begin` only goes to the event ring), screen-parameter changes,
  per-window `didChangeScreen` for Flutter windows, and screen/system
  sleep/wake. 3 s after the last event in a burst, one full snapshot is taken
  (reason `display-settled`).
- **Help ▸ Dump Render State**: an AppKit item added to the NIB's Help menu
  at launch, so it works while every Flutter view is wedged. The snapshot is
  logged, written to the file, and copied to the clipboard, and an alert
  offers to reveal the file.
- **Frame watchdog** (`app/lib/render_diagnostics.dart`,
  `RenderStallWatchdog`): a 1 s Dart timer. A frame that stays scheduled
  (`hasScheduledFrame`) across ticks with no frame drawn in between for 5 s is
  reported once per episode (at most once a minute) as `frame-stall`. The
  watchdog then calls `PlatformDispatcher.scheduleFrame()` directly. The
  binding's own `scheduleFrame` is a no-op while `hasScheduledFrame` is true,
  which is exactly the state a dropped request leaves. When frames resume, it
  logs `frame-stall-recovered` with `afterRerequest`, which shows whether a
  plain re-request is enough to recover. A tick that comes more than 3
  intervals late (sleep) restarts the pending clock, so a frame owed across a
  sleep does not read as a stall on wake.
- **Activation check**: 1 s after the app becomes active with a visible
  Flutter window, the runner asks Dart for its state and logs it only if it
  looks wrong (`framesEnabled` false, lifecycle not `resumed`, a reported
  stall, or a frame pending for more than 2 s). This covers the "lifecycle
  stuck at hidden" theory, where the watchdog stays quiet because a refused
  `scheduleFrame` never sets `hasScheduledFrame`.

A snapshot has two halves:

- **native**: app active/hidden/occlusion, online displays, and the main
  display. Per screen: the display id, whether it is active/online/asleep, and
  whether `CVDisplayLinkCreateWithCGDisplay` succeeds right now, with its
  nominal period. This mirrors the engine's `RegisterDisplayLink`, which
  ignores that CVReturn. Per Flutter window: the number, visibility, key/main,
  occlusion, its screen's display id, `viewIdentifier`, and how many of the
  engine's hidden `_FlutterDisplayLinkView`s are in the view tree and in this
  window. The native event ring is included too.
- **dart**: `lifecycleState`, `framesEnabled`, `hasScheduledFrame`,
  `schedulerPhase`, `framesDrawn`, `lastFrameAgoMs`, `framePendingForMs`, and
  watchdog state. Per `FlutterView`: id, physical size, DPR, whether a
  `RenderView` is attached, and its display id/refresh rate. If
  `FlutterView.display` throws, `displayError` is reported, which happens when
  a view points at a display the engine dropped. The snapshot also lists
  render views with no platform view, the engine's display list, and an event
  ring of lifecycle/metrics changes and runner requests.

The unified log truncates long messages, so one snapshot is written as parts
of 800 bytes: `render-state #<serial> <reason> <i>/<n> <json chunk>`. To
reassemble, concatenate the parts of one serial in order. Typical capture:

```sh
log show --last 2h --predicate 'subsystem == "dev.milanko.dartpdf" && category == "render"'
```

## Notes

- Dart installs it from `main.dart` (`RenderDiagnostics.installIfSupported`,
  macOS only, before any view exists). The channel is
  `dev.milanko.dartpdf/render_diagnostics`. Native calls `snapshot`
  (`{reason}`), and Dart calls `report` (`{reason, dart}`). If Dart does not
  answer within 2 s, the native half is logged with `dart: "no-reply"`, which
  is itself a finding.
- Cost: one 1 s Dart timer and one persistent frame callback that increments
  a counter. No `addTimingsCallback`, because that would make the engine
  collect FrameTiming for every frame in release.
- `CVDisplayLinkCreateWithCGDisplay` is deprecated on macOS 15. The probe uses
  it anyway, because it is what Flutter 3.50's `FlutterDisplayLink.mm` calls.
- Tests: `app/test/render_diagnostics_test.dart` covers the watchdog policy
  (threshold, once per episode, rate limit, sleep gap, clock step) and the
  snapshot/report channel round trips.
