# macOS display-link repair for windows that stop painting (#1346)

A follow-up to
[2026-12-02-macos-render-stall-diagnostics.md](2026-12-02-macos-render-stall-diagnostics.md).
In the reported freeze, moving the window to another display did not bring it
back. That ruled out the plain "dead CVDisplayLink" theory, because a move
makes the engine rebuild its link. Reading Flutter 3.50's macOS embedder (the
engine sources ship in the SDK at
`~/fvm/versions/3.50.0/engine/src/flutter/shell/platform/darwin/macos/framework/Source/`)
turns up a path that fits every symptom, including the failed move.

## The NaN vsync

1. `FlutterDisplayLink.mm`, `DisplayLinkManager::RegisterDisplayLink`, calls
   `CVDisplayLinkCreateWithCGDisplay` and ignores the `CVReturn`. The
   reporter's log has CoreVideo rejecting exactly that call during each
   reconfiguration (`-6670`, invalid display).
2. `GetNominalOutputPeriod` returns `timeValue / timeScale` without checking
   either. A link with no usable display reports an indefinite `CVTime`
   (`timeScale` 0), so the period is `0/0 = NaN`.
3. `FlutterVSyncWaiter waitForVSync:` takes the timer path when the link is
   paused, which is the normal idle state. Its "no display" check is
   `tick_interval == 0`, and NaN passes it. The phase and delay math then
   produce `delay = NaN` (`std::max(NaN, 0.0)` returns NaN).
4. `FlutterRunLoop.perform(afterDelay:)` stores the task with
   `targetTime = now + NaN`. `performExpiredTasks` runs only tasks with
   `targetTime <= now`, which is never true for NaN, and `rearmTimer`'s `min`
   ignores it. So the vsync baton sits in the task list forever.
5. `shell/common/animator.cc`'s `RequestFrame` returns early while
   `pending_frame_semaphore_` is taken, and only that vsync's `BeginFrame`
   releases it. The engine therefore drops every later frame request,
   including `PlatformDispatcher.scheduleFrame()` from the Dart watchdog.

Moving the window does call `updateScreen` and starts a healthy link. But the
baton was given to the dead timer, not parked as `_pendingBaton`, so the new
link's first tick finds nothing to deliver and pauses again. That explains why
no `CVDisplayLink` thread was running in the frozen process while Dart still
handled channel traffic.

A second path, also in the engine: `-[FlutterEngine onVSync:]` sends every
request to the waiter of whichever view `_vsyncWaiters.keyEnumerator` returns
first (`TODO(knopp)`, flutter/flutter#142845). With several windows, a
stale link on one of them stalls them all.

## The repair (`app/macos/Runner/DisplayLinkRepair.swift`)

- `DisplayLinkRepair.install()` runs first thing in
  `applicationDidFinishLaunching`, in both bootstrap modes. It replaces
  `-[_FlutterDisplayLink nominalOutputRefreshPeriod]` with a wrapper that
  returns 0 for a non-finite or negative period. The engine reads 0 as "no
  display" and synthesizes the vsync with a zero-delay timer, so the baton is
  delivered. The swap checks that the class exists, that it implements the
  method itself (not inherited), and that the type encoding returns a double
  (`d16@0:8`). If any check fails it records why in `status` and does nothing.
  Clamps are counted, and the first clamp of each episode is logged as an
  error, so the next report shows whether this path fired.
- `DisplayLinkRepair.rebindDisplayLinks(in:reason:)` posts the engine's
  private `FlutterDisplayLinkViewDidMoveToWindow` notification for each
  `_FlutterDisplayLinkView` in a Flutter window. Each one's
  `_FlutterDisplayLink` (the only observer, filtered by object) runs
  `updateScreen`, which releases the old CVDisplayLink and creates one for
  the window's current screen. A baton parked as `_pendingBaton` on a link
  bound to a vanished display is then delivered. A synthetic
  `NSWindowDidChangeScreenNotification` would also work, but `FlutterEngine`
  and AppKit observe that one too.
- Callers: `RenderDiagnostics` once a display change settles, after the
  settled snapshot is logged so the log keeps the pre-repair state; the
  activation check when a frame is stalled or pending; and the Dart watchdog
  through the channel's new `rebindDisplayLinks` method.
- Dart (`app/lib/render_diagnostics.dart`): on `frame-stall` the watchdog
  re-requests the frame as before, then asks for a rebind. It asks again every
  30 s (`rebindInterval`) while the stall lasts, because a rebind made while
  CoreVideo still rejects the display gets a link that never ticks either.
  `frame-stall-recovered` reports `displayLinkRebinds`. Snapshots carry
  `displayLinkRebindsThisStall` (Dart) and `native.displayLinkRepair`
  (install state, clamp counts, last clamped value, last rebind).

## Caveats

- This patches engine internals: `_FlutterDisplayLink`,
  `nominalOutputRefreshPeriod`, `_FlutterDisplayLinkView`, and the
  notification name. Re-check them on every Flutter upgrade. The
  `install` / `periodClamps` fields in a snapshot show whether the swap is
  still active. Remove the repair once upstream checks the `CVReturn` and
  treats a non-finite period as "no display".
- Repair 1 only prevents the loss; it cannot recover a baton already in the
  NaN timer. Nothing outside the engine can. A process frozen before this
  build still needs a relaunch.
- Unverified on hardware: this session has no Swift toolchain. The first
  compile is the macOS CI build. A hotplug repro on a Mac (unplug and replug
  the dock a few times, then check `periodClamps` with Help ▸ Dump Render
  State) is still owed. The issue stays open until a real occurrence, or its
  absence, confirms it.
- An upstream report for flutter/flutter is worth filing with steps 1–5
  above. The fixes are small: check the `CVReturn`, return 0 for a
  `timeScale` of 0, and test `!(tick_interval > 0)` instead of `== 0` in the
  waiter.
