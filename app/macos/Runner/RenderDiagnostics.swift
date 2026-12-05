import Cocoa
import CoreVideo
import FlutterMacOS
import os

/// Render-state diagnostics for windows that stop painting (#1346).
///
/// A release build writes nothing from Dart to the unified log and cannot be
/// attached to, so a frozen window left no way to tell whether the scheduler
/// never asked for a frame, asked and the engine's vsync waiter never answered
/// (a dead CVDisplayLink after a display reconfiguration), or had frames
/// disabled by a stuck lifecycle. This records, under subsystem
/// `dev.milanko.dartpdf`, category `render`:
///
/// - display topology events (CoreGraphics reconfiguration callbacks, screen
///   parameter changes, per-window screen changes, sleep/wake), each followed
///   by a full snapshot once the topology has settled;
/// - snapshots the Dart frame watchdog sends when a frame stays scheduled
///   (`report` on the channel; see `app/lib/render_diagnostics.dart`);
/// - an on-demand snapshot from **Help ▸ Dump Render State**, an AppKit menu
///   item, so it works when every Flutter view is wedged. That one is also
///   copied to the clipboard.
///
/// A snapshot joins the native half (each Flutter window's number, screen,
/// visibility, occlusion and Flutter view id; each screen's display id and
/// whether CoreVideo can still create a display link for it) with the Dart
/// half (lifecycle, framesEnabled, hasScheduledFrame, time since the last
/// frame, per-view display ids). Every snapshot is also appended to
/// `~/Library/Logs/DartPDF/render-diagnostics.log` inside the app container,
/// which survives a force quit and can be attached to a report.
///
/// It also drives the runtime repair in `DisplayLinkRepair.swift`. Once a
/// display change settles, after the snapshot that records the state it left
/// behind, every Flutter window's display link is rebound to its current
/// screen. The Dart watchdog asks for the same rebind (`rebindDisplayLinks`)
/// while a frame is stalled. Snapshots include the repair's counters under
/// `native.displayLinkRepair`.
final class RenderDiagnostics: NSObject {
  static let shared = RenderDiagnostics()

  private static let channelName = "dev.milanko.dartpdf/render_diagnostics"
  /// The unified log truncates long messages; snapshots are split into parts.
  private static let logChunkBytes = 800
  private static let maxEvents = 24
  private static let maxLogFileBytes: UInt64 = 2 * 1024 * 1024

  private let log = Logger(subsystem: "dev.milanko.dartpdf", category: "render")
  private let fileQueue = DispatchQueue(label: "dev.milanko.dartpdf.render-diagnostics")
  private var channel: FlutterMethodChannel?
  private weak var servicesWindow: NSWindow?
  private var observers: [(NotificationCenter, NSObjectProtocol)] = []
  private var started = false
  private var settleWork: DispatchWorkItem?
  private var activationWork: DispatchWorkItem?
  private var events: [(Date, String)] = []
  private var snapshotSerial = 0

  /// Wires the method channel. Called once the engine exists.
  func attach(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: Self.channelName, binaryMessenger: binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "report":
        let reason = args?["reason"] as? String ?? "dart"
        let dart = args?["dart"] ?? NSNull()
        self.record("dart:\(reason)")
        self.emit(reason: reason, dart: dart, level: .error)
        result(nil)
      case "rebindDisplayLinks":
        let reason = args?["reason"] as? String ?? "dart"
        result(self.rebindDisplayLinks(reason: "dart:\(reason)"))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  /// Installs the observers and the Help menu item. [servicesWindow] is the
  /// hidden NIB window of the multi-window bootstrap, excluded from checks.
  func start(servicesWindow: NSWindow?) {
    guard !started else { return }
    started = true
    self.servicesWindow = servicesWindow
    installMenuItem()

    let center = NotificationCenter.default
    observe(center, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in
      self?.screenEvent("screen-parameters-changed")
    }
    observe(center, NSWindow.didChangeScreenNotification) { [weak self] note in
      guard let self, let window = note.object as? NSWindow,
            self.isFlutterWindow(window) else { return }
      let screen = Self.displayID(of: window.screen).map { String($0) } ?? "none"
      self.screenEvent("window-\(window.windowNumber)-screen-\(screen)")
    }
    observe(center, NSApplication.didBecomeActiveNotification) { [weak self] _ in
      self?.scheduleActivationCheck()
    }

    let workspace = NSWorkspace.shared.notificationCenter
    observe(workspace, NSWorkspace.screensDidSleepNotification) { [weak self] _ in
      self?.screenEvent("screens-did-sleep", settle: false)
    }
    observe(workspace, NSWorkspace.screensDidWakeNotification) { [weak self] _ in
      self?.screenEvent("screens-did-wake")
    }
    observe(workspace, NSWorkspace.willSleepNotification) { [weak self] _ in
      self?.screenEvent("system-will-sleep", settle: false)
    }
    observe(workspace, NSWorkspace.didWakeNotification) { [weak self] _ in
      self?.screenEvent("system-did-wake")
    }

    CGDisplayRegisterReconfigurationCallback(
      Self.reconfigurationCallback, Unmanaged.passUnretained(self).toOpaque())
  }

  func stop() {
    for (center, observer) in observers {
      center.removeObserver(observer)
    }
    observers.removeAll()
    if started {
      CGDisplayRemoveReconfigurationCallback(
        Self.reconfigurationCallback, Unmanaged.passUnretained(self).toOpaque())
    }
    started = false
  }

  // MARK: - Events

  private static let reconfigurationCallback: CGDisplayReconfigurationCallBack = {
    display, flags, userInfo in
    guard let userInfo else { return }
    let diagnostics = Unmanaged<RenderDiagnostics>.fromOpaque(userInfo)
      .takeUnretainedValue()
    let describe = { diagnostics.displayReconfigured(display, flags) }
    if Thread.isMainThread {
      describe()
    } else {
      DispatchQueue.main.async(execute: describe)
    }
  }

  private func displayReconfigured(
    _ display: CGDirectDisplayID, _ flags: CGDisplayChangeSummaryFlags
  ) {
    let names: [(CGDisplayChangeSummaryFlags, String)] = [
      (.beginConfigurationFlag, "begin"),
      (.movedFlag, "moved"),
      (.setMainFlag, "setMain"),
      (.setModeFlag, "setMode"),
      (.addFlag, "add"),
      (.removeFlag, "remove"),
      (.enabledFlag, "enabled"),
      (.disabledFlag, "disabled"),
      (.mirrorFlag, "mirror"),
      (.unMirrorFlag, "unMirror"),
      (.desktopShapeChangedFlag, "desktopShape"),
    ]
    let described = names.filter { flags.contains($0.0) }.map { $0.1 }
      .joined(separator: ",")
    if flags == .beginConfigurationFlag {
      // Every change is bracketed by a begin; keep it in the ring only.
      record("display-\(display):begin")
      return
    }
    screenEvent("display-\(display):\(described)")
  }

  private func screenEvent(_ what: String, settle: Bool = true) {
    record(what)
    log.notice("display event \(what, privacy: .public)")
    guard settle else { return }
    // Coalesce a reconfiguration burst; snapshot once the topology settles,
    // which is when a dead display link would already have been chosen.
    settleWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.settleWork = nil
      // Snapshot first, so the log shows what the change left behind, then
      // rebuild every link for the settled topology. Both halves of the
      // snapshot are taken when Dart answers (within 2 s), so the rebind
      // waits for that.
      self.captureSnapshot(reason: "display-settled", level: .default) { [weak self] _, _ in
        self?.rebindDisplayLinks(reason: "display-settled")
      }
    }
    settleWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
  }

  /// On activation the engine forces the lifecycle back to `resumed` when a
  /// window is visible. A second later, a visible Flutter window whose Dart
  /// side still says frames are off, or still owes a frame, is logged.
  private func scheduleActivationCheck() {
    activationWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.activationWork = nil
      guard self.flutterWindows().contains(where: { $0.isVisible && !$0.isMiniaturized })
      else { return }
      self.requestDartSnapshot(reason: "activation-check") { dart in
        guard let dart = dart as? [String: Any] else {
          self.emit(reason: "activation-check-no-dart", dart: dart ?? NSNull(), level: .error)
          return
        }
        let framesEnabled = dart["framesEnabled"] as? Bool ?? true
        let lifecycle = dart["lifecycleState"] as? String
        let stalled = dart["stalled"] as? Bool ?? false
        let pendingMs = dart["framePendingForMs"] as? Int ?? 0
        if !framesEnabled || lifecycle != "resumed" || stalled || pendingMs > 2000 {
          self.emit(reason: "activation-check-suspicious", dart: dart, level: .error)
          if stalled || pendingMs > 2000 {
            self.rebindDisplayLinks(reason: "activation-check")
          }
        }
      }
    }
    activationWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
  }

  /// Rebinds the display link of every Flutter window, visible or not. See
  /// `DisplayLinkRepair.rebindDisplayLinks`.
  @discardableResult
  private func rebindDisplayLinks(reason: String) -> Int {
    let count = DisplayLinkRepair.rebindDisplayLinks(in: flutterWindows(), reason: reason)
    record("rebind:\(reason):\(count)")
    return count
  }

  private func record(_ what: String) {
    events.append((Date(), what))
    if events.count > Self.maxEvents {
      events.removeFirst(events.count - Self.maxEvents)
    }
  }

  // MARK: - Help ▸ Dump Render State

  private func installMenuItem() {
    guard let mainMenu = NSApp.mainMenu else { return }
    let helpMenu = NSApp.helpMenu
      ?? mainMenu.items.first(where: { $0.submenu?.title == "Help" })?.submenu
    guard let helpMenu else { return }
    let item = NSMenuItem(
      title: "Dump Render State",
      action: #selector(dumpRenderStateFromMenu(_:)),
      keyEquivalent: "")
    item.target = self
    helpMenu.addItem(item)
  }

  @objc private func dumpRenderStateFromMenu(_ sender: Any?) {
    captureSnapshot(reason: "menu", level: .error) { text, file in
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      pasteboard.setString(text, forType: .string)
      let alert = NSAlert()
      alert.messageText = "Render state copied"
      var info = "The render diagnostics were copied to the clipboard and "
        + "written to the system log (subsystem dev.milanko.dartpdf, "
        + "category render)."
      if let file {
        info += "\n\nThey were also appended to \(file.path)."
      }
      alert.informativeText = info
      alert.addButton(withTitle: "OK")
      if let file {
        alert.addButton(withTitle: "Show in Finder")
        if alert.runModal() == .alertSecondButtonReturn {
          NSWorkspace.shared.activateFileViewerSelecting([file])
        }
      } else {
        alert.runModal()
      }
    }
  }

  // MARK: - Snapshots

  private func captureSnapshot(
    reason: String, level: OSLogType,
    completion: ((String, URL?) -> Void)? = nil
  ) {
    requestDartSnapshot(reason: reason) { [weak self] dart in
      guard let self else { return }
      let text = self.emit(reason: reason, dart: dart ?? "no-reply", level: level)
      completion?(text, self.logFileURL)
    }
  }

  /// Asks Dart for its half. Answers `nil` after 2 s: a Dart isolate that
  /// stopped answering channel calls is itself the finding.
  private func requestDartSnapshot(reason: String, completion: @escaping (Any?) -> Void) {
    guard let channel else {
      completion(nil)
      return
    }
    var answered = false
    let finish: (Any?) -> Void = { value in
      guard !answered else { return }
      answered = true
      completion(value)
    }
    channel.invokeMethod("snapshot", arguments: ["reason": reason]) { result in
      if let error = result as? FlutterError {
        finish("error:\(error.code)")
      } else if let result, (result as AnyObject) === FlutterMethodNotImplemented {
        finish("not-implemented")
      } else {
        finish(result)
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { finish(nil) }
  }

  /// Writes one snapshot to the unified log (split into parts) and the log
  /// file, and returns the JSON text.
  @discardableResult
  private func emit(reason: String, dart: Any, level: OSLogType) -> String {
    snapshotSerial += 1
    let serial = snapshotSerial
    let payload: [String: Any] = [
      "reason": reason,
      "time": ISO8601DateFormatter().string(from: Date()),
      "native": nativeSnapshot(),
      "dart": Self.jsonSafe(dart),
    ]
    let text: String
    if let data = try? JSONSerialization.data(
      withJSONObject: payload, options: [.sortedKeys]),
       let json = String(data: data, encoding: .utf8) {
      text = json
    } else {
      text = "{\"reason\":\"\(reason)\",\"error\":\"unserializable\"}"
    }

    let bytes = Array(text.utf8)
    let parts = max(1, (bytes.count + Self.logChunkBytes - 1) / Self.logChunkBytes)
    for part in 0..<parts {
      let start = part * Self.logChunkBytes
      let end = min(bytes.count, start + Self.logChunkBytes)
      let chunk = String(decoding: bytes[start..<end], as: UTF8.self)
      log.log(
        level: level,
        "render-state #\(serial, privacy: .public) \(reason, privacy: .public) \(part + 1, privacy: .public)/\(parts, privacy: .public) \(chunk, privacy: .public)")
    }
    appendToFile(text)
    return text
  }

  private func nativeSnapshot() -> [String: Any] {
    let app = NSApplication.shared
    var online = [CGDirectDisplayID](repeating: 0, count: 16)
    var onlineCount: UInt32 = 0
    CGGetOnlineDisplayList(UInt32(online.count), &online, &onlineCount)
    let now = Date()
    return [
      "isActive": app.isActive,
      "isHidden": app.isHidden,
      "appOcclusionVisible": app.occlusionState.contains(.visible),
      "mainDisplay": Int(CGMainDisplayID()),
      "onlineDisplays": online.prefix(Int(onlineCount)).map { Int($0) },
      "screens": NSScreen.screens.map { self.screenSnapshot($0) },
      "windows": app.windows.filter { self.isFlutterWindow($0) }.map { self.windowSnapshot($0) },
      "displayLinkRepair": DisplayLinkRepair.status,
      "events": events.map { event -> [String: Any] in
        ["what": event.1, "agoMs": Int(now.timeIntervalSince(event.0) * 1000)]
      },
    ]
  }

  private func screenSnapshot(_ screen: NSScreen) -> [String: Any] {
    var out: [String: Any] = [
      "frame": Self.rect(screen.frame),
      "backingScale": screen.backingScaleFactor,
      "name": screen.localizedName,
      "maxFps": screen.maximumFramesPerSecond,
    ]
    if let id = Self.displayID(of: screen) {
      out["displayId"] = Int(id)
      out["display"] = Self.displayProbe(id)
    }
    return out
  }

  /// Mirrors what Flutter's `DisplayLinkManager::RegisterDisplayLink` does for
  /// this display - it ignores the CVReturn - and reports whether CoreVideo
  /// would hand it a working link right now.
  private static func displayProbe(_ id: CGDirectDisplayID) -> [String: Any] {
    var out: [String: Any] = [
      "active": CGDisplayIsActive(id) != 0,
      "online": CGDisplayIsOnline(id) != 0,
      "asleep": CGDisplayIsAsleep(id) != 0,
    ]
    var link: CVDisplayLink?
    let status = CVDisplayLinkCreateWithCGDisplay(id, &link)
    out["linkCreateStatus"] = Int(status)
    if status == kCVReturnSuccess, let link {
      let period = CVDisplayLinkGetNominalOutputVideoRefreshPeriod(link)
      if period.timeScale > 0
          && (period.flags & CVTimeFlags.isIndefinite.rawValue) == 0 {
        out["nominalPeriodSec"] = Double(period.timeValue) / Double(period.timeScale)
      } else {
        out["nominalPeriodSec"] = "indefinite"
      }
    }
    return out
  }

  private func windowSnapshot(_ window: NSWindow) -> [String: Any] {
    var out: [String: Any] = [
      "windowNumber": window.windowNumber,
      "isServicesWindow": window === servicesWindow,
      "isVisible": window.isVisible,
      "isKey": window.isKeyWindow,
      "isMain": window.isMainWindow,
      "isMiniaturized": window.isMiniaturized,
      "isFullScreen": window.styleMask.contains(.fullScreen),
      "occlusionVisible": window.occlusionState.contains(.visible),
      "frame": Self.rect(window.frame),
      "backingScale": window.backingScaleFactor,
    ]
    if let id = Self.displayID(of: window.screen) {
      out["screenDisplayId"] = Int(id)
    } else {
      out["screenDisplayId"] = NSNull()
    }
    if let controller = window.contentViewController as? FlutterViewController {
      out["viewId"] = controller.viewIdentifier
      // The engine's vsync source hangs off a hidden `_FlutterDisplayLinkView`
      // inside the Flutter view; it re-binds to a screen only while it is in
      // a window, so its presence is worth knowing.
      var linkViews = 0
      var linkViewsInWindow = 0
      var flutterViewSize: [Double]?
      Self.walk(controller.view, depth: 0) { view in
        let name = NSStringFromClass(type(of: view))
        if name.contains("DisplayLinkView") {
          linkViews += 1
          if view.window === window { linkViewsInWindow += 1 }
        } else if name == "FlutterView" {
          flutterViewSize = [Double(view.bounds.width), Double(view.bounds.height)]
        }
      }
      out["displayLinkViews"] = linkViews
      out["displayLinkViewsInWindow"] = linkViewsInWindow
      if let flutterViewSize { out["flutterViewSize"] = flutterViewSize }
    }
    return out
  }

  // MARK: - Helpers

  private func observe(
    _ center: NotificationCenter, _ name: Notification.Name,
    _ handler: @escaping (Notification) -> Void
  ) {
    let token = center.addObserver(forName: name, object: nil, queue: .main, using: handler)
    observers.append((center, token))
  }

  private func isFlutterWindow(_ window: NSWindow) -> Bool {
    window === servicesWindow || window.contentViewController is FlutterViewController
  }

  private func flutterWindows() -> [NSWindow] {
    NSApplication.shared.windows.filter {
      $0 !== servicesWindow && $0.contentViewController is FlutterViewController
    }
  }

  private static func walk(_ view: NSView, depth: Int, _ visit: (NSView) -> Void) {
    visit(view)
    guard depth < 4 else { return }
    for child in view.subviews {
      walk(child, depth: depth + 1, visit)
    }
  }

  private static func displayID(of screen: NSScreen?) -> CGDirectDisplayID? {
    guard let number = screen?.deviceDescription[
      NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    else { return nil }
    return CGDirectDisplayID(number.uint32Value)
  }

  private static func rect(_ rect: NSRect) -> [Double] {
    [Double(rect.origin.x), Double(rect.origin.y),
     Double(rect.size.width), Double(rect.size.height)]
  }

  /// Channel values arrive as Foundation objects; anything JSON cannot carry
  /// (NaN, typed data) becomes a string rather than failing the whole line.
  private static func jsonSafe(_ value: Any) -> Any {
    switch value {
    case let dict as [String: Any]:
      return dict.mapValues(jsonSafe)
    case let list as [Any]:
      return list.map(jsonSafe)
    case let number as NSNumber:
      let double = number.doubleValue
      return double.isFinite ? number : "\(double)"
    case is String, is NSNull:
      return value
    default:
      return "\(value)"
    }
  }

  private lazy var logFileURL: URL? = {
    guard let library = FileManager.default.urls(
      for: .libraryDirectory, in: .userDomainMask).first
    else { return nil }
    return library.appendingPathComponent("Logs/DartPDF/render-diagnostics.log")
  }()

  private func appendToFile(_ line: String) {
    guard let url = logFileURL else { return }
    fileQueue.async {
      let manager = FileManager.default
      try? manager.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      if let size = (try? manager.attributesOfItem(atPath: url.path))?[.size] as? UInt64,
         size > Self.maxLogFileBytes {
        let previous = url.deletingPathExtension().appendingPathExtension("1.log")
        try? manager.removeItem(at: previous)
        try? manager.moveItem(at: url, to: previous)
      }
      let data = Data((line + "\n").utf8)
      if let handle = try? FileHandle(forWritingTo: url) {
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
      } else {
        try? data.write(to: url)
      }
    }
  }
}
