import Cocoa
import ObjectiveC
import os

/// Runtime repairs for Flutter 3.50's macOS vsync path, which can stop
/// producing frames for good after a display reconfiguration (#1346).
///
/// The engine (`FlutterDisplayLink.mm` + `FlutterVSyncWaiter.mm`) has two
/// ways to lose a frame request after monitors come and go:
///
/// 1. **NaN refresh period.** `DisplayLinkManager::RegisterDisplayLink`
///    ignores the `CVReturn` of `CVDisplayLinkCreateWithCGDisplay`. During a
///    reconfiguration CoreVideo rejects the display (`-6670`,
///    `kCVReturnInvalidDisplay`), and a link with no usable display reports an
///    indefinite nominal period (`timeScale` 0). The engine divides it
///    anyway, so `nominalOutputRefreshPeriod` is `0/0 = NaN`. The vsync
///    waiter's "no display, use a timer" fallback only checks `== 0`, so NaN
///    goes on to compute the timer delay, which also comes out NaN.
///    `FlutterRunLoop` keeps a task whose target time is NaN forever and
///    never runs it (`NaN <= now` is false). The engine's `Animator` holds its
///    single frame slot until that vsync answers, so it drops every later
///    request, including `PlatformDispatcher.scheduleFrame`. Moving the
///    window rebuilds the display link, but nothing is waiting on it, so the
///    window stays frozen. That matches the report in #1346.
///
///    [install] swaps `-[_FlutterDisplayLink nominalOutputRefreshPeriod]` so
///    a non-finite or negative period reads as 0. The engine treats 0 as "no
///    display" and synthesizes the vsync with a zero-delay timer, so the
///    frame is delivered.
///
/// 2. **Link bound to a vanished display.** The engine only rebinds a link on
///    a per-window `didChangeScreen` or when its view moves window. A display
///    that is re-enumerated under a window (5 → 6 here) can leave the link on
///    an id that never ticks again. A request parked as `_pendingBaton` then
///    waits forever. In multi-window mode the engine sends every view's
///    request to one arbitrary view's waiter (flutter/flutter#142845), so one
///    stale window can freeze all of them.
///
///    [rebindDisplayLinks] makes each window's link call `updateScreen`, which
///    releases its CVDisplayLink and creates a fresh one for the window's
///    current screen. A parked request is delivered on the new link's first
///    tick. It posts the engine's private
///    `FlutterDisplayLinkViewDidMoveToWindow` notification for each hidden
///    `_FlutterDisplayLinkView`. Only that view's own `_FlutterDisplayLink`
///    observes it, so nothing else in AppKit or the engine sees a fake event.
///    `RenderDiagnostics` calls it once a display change settles, and the
///    Dart frame watchdog calls it while a frame is stalled.
///
/// Both rely on engine internals: class, selector and notification names.
/// They check what they find and do nothing if the engine changes shape.
/// [status] records which one happened. Remove this once the engine checks
/// the CVReturn and treats a non-finite period as "no display".
enum DisplayLinkRepair {
  private static let log = Logger(subsystem: "dev.milanko.dartpdf", category: "render")

  private static let linkClassName = "_FlutterDisplayLink"
  private static let linkViewClassName = "_FlutterDisplayLinkView"
  private static let periodSelectorName = "nominalOutputRefreshPeriod"
  private static let linkViewMovedNotification =
    Notification.Name("FlutterDisplayLinkViewDidMoveToWindow")

  // Main thread only. The engine reads the period on the main thread
  // (`FML_DCHECK(NSThread.isMainThread)`), and every other entry point here
  // is called from AppKit notifications or the method channel, which are
  // also on the main thread.
  private static var installState = "not-installed"
  private static var clampCount = 0
  private static var clampEpisodes = 0
  private static var clamping = false
  private static var lastClampedValue: String?
  private static var lastClampAt: Date?
  private static var rebindCount = 0
  private static var lastRebind: (at: Date, reason: String, links: Int)?

  /// Replaces the engine's period getter with one that never returns NaN.
  /// Safe to call more than once. Call it on the main thread before or after
  /// the engine starts. The swap is class-wide, so links that already exist
  /// are covered.
  static func install() {
    guard installState == "not-installed" else { return }
    guard let linkClass = NSClassFromString(linkClassName) else {
      skip("class \(linkClassName) not found")
      return
    }
    let selector = NSSelectorFromString(periodSelectorName)
    guard ownsMethod(linkClass, selector),
          let method = class_getInstanceMethod(linkClass, selector)
    else {
      skip("\(linkClassName) does not implement \(periodSelectorName)")
      return
    }
    // `- (CFTimeInterval)nominalOutputRefreshPeriod` encodes as "d16@0:8".
    // Anything else means the engine changed the method, and calling the
    // original through the wrong signature would be undefined.
    guard let encoding = method_getTypeEncoding(method),
          String(cString: encoding).hasPrefix("d")
    else {
      skip("unexpected signature for \(periodSelectorName)")
      return
    }

    typealias Getter = @convention(c) (AnyObject, Selector) -> CFTimeInterval
    let original = unsafeBitCast(method_getImplementation(method), to: Getter.self)
    let replacement: @convention(block) (AnyObject) -> CFTimeInterval = { link in
      DisplayLinkRepair.sanitize(original(link, selector))
    }
    method_setImplementation(method, imp_implementationWithBlock(replacement))
    installState = "installed"
    log.notice("display-link repair installed")
  }

  /// Makes every Flutter display link in [windows] rebind to its window's
  /// current screen. Returns how many links were asked to rebind.
  @discardableResult
  static func rebindDisplayLinks(in windows: [NSWindow], reason: String) -> Int {
    guard let linkViewClass = NSClassFromString(linkViewClassName) else {
      log.error(
        "display-link rebind skipped (\(reason, privacy: .public)): \(linkViewClassName, privacy: .public) not found")
      return 0
    }
    var linkViews: [NSView] = []
    for window in windows {
      guard let root = window.contentViewController?.view ?? window.contentView
      else { continue }
      collect(root, depth: 0, into: &linkViews) { view in
        // A link only rebinds to a screen while its view is in a window.
        view.isKind(of: linkViewClass) && view.window === window
      }
    }
    for view in linkViews {
      NotificationCenter.default.post(name: linkViewMovedNotification, object: view)
    }
    rebindCount += linkViews.count
    lastRebind = (at: Date(), reason: reason, links: linkViews.count)
    log.notice(
      "display-link rebind (\(reason, privacy: .public)): \(linkViews.count, privacy: .public) link(s)")
    return linkViews.count
  }

  /// JSON-safe state for render-state snapshots.
  static var status: [String: Any] {
    let now = Date()
    var out: [String: Any] = [
      "install": installState,
      "periodClamps": clampCount,
      "periodClampEpisodes": clampEpisodes,
      "clampingNow": clamping,
      "rebinds": rebindCount,
    ]
    if let lastClampedValue { out["lastClampedPeriod"] = lastClampedValue }
    if let lastClampAt {
      out["lastClampAgoMs"] = Int(now.timeIntervalSince(lastClampAt) * 1000)
    }
    if let rebind = lastRebind {
      out["lastRebind"] = [
        "reason": rebind.reason,
        "links": rebind.links,
        "agoMs": Int(now.timeIntervalSince(rebind.at) * 1000),
      ] as [String: Any]
    }
    return out
  }

  // MARK: - Internals

  private static func sanitize(_ period: CFTimeInterval) -> CFTimeInterval {
    // 0 is the engine's own "no display" answer and is handled correctly.
    if period.isFinite && period >= 0 {
      if clamping {
        clamping = false
        log.notice("display-link period valid again: \(period, privacy: .public)s")
      }
      return period
    }
    clampCount += 1
    lastClampedValue = "\(period)"
    lastClampAt = Date()
    if !clamping {
      clamping = true
      clampEpisodes += 1
      // Once per episode: the getter runs on every vsync request.
      log.error(
        "display-link period was \(period, privacy: .public); using timer vsync (episode \(clampEpisodes, privacy: .public))")
    }
    return 0
  }

  private static func skip(_ why: String) {
    installState = "skipped: \(why)"
    log.error("display-link repair not installed: \(why, privacy: .public)")
  }

  /// Whether [cls] implements [selector] itself rather than inheriting it.
  /// Swapping an inherited implementation would change the superclass.
  private static func ownsMethod(_ cls: AnyClass, _ selector: Selector) -> Bool {
    var count: UInt32 = 0
    guard let methods = class_copyMethodList(cls, &count) else { return false }
    defer { free(methods) }
    for index in 0..<Int(count) where method_getName(methods[index]) == selector {
      return true
    }
    return false
  }

  private static func collect(
    _ view: NSView, depth: Int, into out: inout [NSView],
    where matches: (NSView) -> Bool
  ) {
    if matches(view) { out.append(view) }
    guard depth < 4 else { return }
    for child in view.subviews {
      collect(child, depth: depth + 1, into: &out, where: matches)
    }
  }
}
