import Cocoa
import Darwin
import FlutterMacOS

enum DartPdfWindowingBootstrap {
  // Dart enables Flutter's matching framework feature before binding
  // initialization. The runner must therefore never attach an implicit view.
  static let isEnabled = true
}

/// Runs security-scoped filesystem work away from AppKit's main thread.
///
/// Flutter invokes macOS method-channel handlers on the main thread. A read
/// from an iCloud/OneDrive placeholder may block while File Provider hydrates
/// it, so doing the work inline freezes every frame and input event. The queue
/// is concurrent so one slow remote document does not prevent another restored
/// tab backed by a local file from loading. Results return on the main thread,
/// where Flutter's binary messenger expects them.
final class FileAccessExecutor {
  private let queue: DispatchQueue

  init(
    queue: DispatchQueue = DispatchQueue(
      label: "dev.milanko.dartpdf.file-access",
      qos: .userInitiated,
      attributes: .concurrent)
  ) {
    self.queue = queue
  }

  func perform(
    errorCode: String,
    result: @escaping FlutterResult,
    _ operation: @escaping () throws -> Any?
  ) {
    queue.async {
      do {
        let value = try operation()
        DispatchQueue.main.async {
          result(value)
        }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(
            code: errorCode,
            message: error.localizedDescription,
            details: nil))
        }
      }
    }
  }

  /// Runs native file work without a Flutter result callback.
  ///
  /// AppDelegate uses this for files delivered by Finder before the Flutter
  /// method channels are ready.
  func perform(_ operation: @escaping () -> Void) {
    queue.async(execute: operation)
  }
}

class MainFlutterWindow: NSWindow {
  private let fileAccess = FileAccessExecutor()
  private let trackpadSignature = TrackpadSignatureCapture()
  private var windowDrop: WindowDropService?
  private var channelsConfigured = false

  override func awakeFromNib() {
    // In experimental multi-window mode AppDelegate owns a headless engine and
    // Dart creates every native window. Adding this template view controller
    // first would make Flutter abort when it enables multiview.
    if DartPdfWindowingBootstrap.isEnabled {
      super.awakeFromNib()
      return
    }

    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    configureChannels(
      binaryMessenger: flutterViewController.engine.binaryMessenger,
      registry: flutterViewController)

    super.awakeFromNib()
  }

  /// Rehosts the normal runner's plugins and platform channels on the
  /// headless engine used by Flutter's experimental multi-window bootstrap.
  func configureWindowingEngine(_ engine: FlutterEngine) {
    configureChannels(binaryMessenger: engine.binaryMessenger, registry: engine)
  }

  private func configureChannels(
    binaryMessenger: FlutterBinaryMessenger,
    registry: FlutterPluginRegistry
  ) {
    guard !channelsConfigured else { return }
    channelsConfigured = true

    // Wire the incoming-file channel to the Dart IncomingFileService.
    let channel = FlutterMethodChannel(
      name: "dev.milanko.dartpdf/incoming",
      binaryMessenger: binaryMessenger)
    if let appDelegate = NSApp.delegate as? AppDelegate {
      appDelegate.incomingChannel = channel
      channel.setMethodCallHandler { (call, result) in
        if call.method == "getInitialFiles" {
          result(appDelegate.takeInitialFiles())
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }

    let memoryChannel = FlutterMethodChannel(
      name: "dev.milanko.dartpdf/memory",
      binaryMessenger: binaryMessenger)
    memoryChannel.setMethodCallHandler { (call, result) in
      guard call.method == "snapshot" else {
        result(FlutterMethodNotImplemented)
        return
      }
      var snapshot: [String: Any] = [
        "physicalBytes": Int64(ProcessInfo.processInfo.physicalMemory),
        "lowMemory": false,
      ]
      if let available = Self.availableProcessMemory() {
        snapshot["availableBytes"] = Int64(available)
      }
      result(snapshot)
    }

    // Flutter's multi-window controllers expose their NSWindow pointers to
    // Dart. Resolve the window under the current cursor and convert the point
    // into that Flutter view's top-left logical coordinate system.
    let windowGeometryChannel = FlutterMethodChannel(
      name: "dev.milanko.dartpdf/window_geometry",
      binaryMessenger: binaryMessenger)
    windowGeometryChannel.setMethodCallHandler { (call, result) in
      guard call.method == "locateDrop" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: Any],
            let handles = args["handles"] as? [NSNumber] else {
        result(FlutterError(
          code: "bad_args",
          message: "locateDrop expects a handles list",
          details: nil))
        return
      }

      let registered = Set(handles.map { Int(truncating: $0) })
      let screenPoint = NSEvent.mouseLocation
      guard let window = NSApp.orderedWindows.first(where: { candidate in
        let address = Int(bitPattern: Unmanaged.passUnretained(candidate).toOpaque())
        return registered.contains(address) &&
          candidate.isVisible && candidate.frame.contains(screenPoint)
      }), let contentView = window.contentViewController?.view ?? window.contentView
      else {
        result(nil)
        return
      }

      let windowPoint = window.convertPoint(fromScreen: screenPoint)
      let contentPoint = contentView.convert(windowPoint, from: nil)
      let localY = contentView.isFlipped
        ? contentPoint.y
        : contentView.bounds.height - contentPoint.y
      result([
        "handle": Int(bitPattern: Unmanaged.passUnretained(window).toOpaque()),
        "x": contentPoint.x,
        "y": localY,
      ])
    }

    let fileAccessChannel = FlutterMethodChannel(
      name: "dev.milanko.dartpdf/file_access",
      binaryMessenger: binaryMessenger)
    fileAccessChannel.setMethodCallHandler { (call, result) in
      switch call.method {
      case "bookmarkForPath":
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else {
          result(FlutterError(
            code: "bad_args",
            message: "bookmarkForPath expects a path",
            details: nil))
          return
        }
        self.createBookmark(path: path, result: result)
      case "readFile":
        guard let args = call.arguments as? [String: Any],
              let bookmark = args["bookmark"] as? String else {
          result(FlutterError(
            code: "bad_args",
            message: "readFile expects a bookmark",
            details: nil))
          return
        }
        self.readFile(bookmark: bookmark, result: result)
      case "writeFile":
        guard let args = call.arguments as? [String: Any],
              let bookmark = args["bookmark"] as? String,
              let typed = args["bytes"] as? FlutterStandardTypedData else {
          result(FlutterError(
            code: "bad_args",
            message: "writeFile expects a bookmark and bytes",
            details: nil))
          return
        }
        self.writeFile(bookmark: bookmark, bytes: typed.data, result: result)
      case "fileLength":
        guard let args = call.arguments as? [String: Any],
              let bookmark = args["bookmark"] as? String else {
          result(FlutterError(
            code: "bad_args",
            message: "fileLength expects a bookmark",
            details: nil))
          return
        }
        self.fileLength(bookmark: bookmark, result: result)
      case "readFileRange":
        guard let args = call.arguments as? [String: Any],
              let bookmark = args["bookmark"] as? String,
              let offset = args["offset"] as? Int,
              let length = args["length"] as? Int else {
          result(FlutterError(
            code: "bad_args",
            message: "readFileRange expects a bookmark, offset and length",
            details: nil))
          return
        }
        self.readFileRange(
          bookmark: bookmark, offset: offset, length: length, result: result)
      case "revealFile":
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String else {
          result(FlutterError(
            code: "bad_args",
            message: "revealFile expects a path",
            details: nil))
          return
        }
        self.revealFile(
          path: path, bookmark: args["bookmark"] as? String, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let imageClipboardChannel = FlutterMethodChannel(
      name: "dev.milanko.dartpdf/image_clipboard",
      binaryMessenger: binaryMessenger)
    imageClipboardChannel.setMethodCallHandler { (call, result) in
      if call.method == "markLocalCopy" {
        SnapshotClipboard.shared.markLocalCopy()
        result(nil)
        return
      }
      if call.method == "copySnapshot" {
        guard let args = call.arguments as? [String: Any],
              let pdf = args["pdf"] as? FlutterStandardTypedData,
              let png = args["png"] as? FlutterStandardTypedData else {
          result(FlutterError(code: "bad_args",
            message: "copySnapshot expects PDF and PNG bytes", details: nil))
          return
        }
        result(SnapshotClipboard.shared.copy(pdf: pdf.data, png: png.data))
        return
      }
      if call.method == "readPdf" {
        result(SnapshotClipboard.shared.readExternalPdf().map {
          ["pdf": FlutterStandardTypedData(bytes: $0),
           "changeToken": NSPasteboard.general.changeCount] as [String: Any]
        })
        return
      }
      if call.method == "readImage" {
        let externalOnly = (call.arguments as? [String: Any])?["externalOnly"] as? Bool ?? false
        if externalOnly && SnapshotClipboard.shared.isLocalCopy {
          result(nil)
          return
        }
        result(self.readImageFromClipboard())
        return
      }
      guard call.method == "copyPng" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let typed = call.arguments as? FlutterStandardTypedData else {
        result(FlutterError(
          code: "bad_args",
          message: "copyPng expects PNG bytes",
          details: nil))
        return
      }
      let pasteboard = NSPasteboard.general
      pasteboard.clearContents()
      result(pasteboard.setData(typed.data, forType: .png))
    }

    let trackpadSignatureChannel = FlutterEventChannel(
      name: "dev.milanko.dartpdf/trackpad_signature",
      binaryMessenger: binaryMessenger)
    trackpadSignatureChannel.setStreamHandler(trackpadSignature)
    FlutterMethodChannel(
      name: "dev.milanko.dartpdf/trackpad_signature_support",
      binaryMessenger: binaryMessenger
    ).setMethodCallHandler { (call, result) in
      guard call.method == "isAvailable" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(TrackpadSignatureCapture.isAvailable())
    }

    // desktop_drop cannot attach to the headless engine's (absent) implicit
    // view; Dart registers each window it creates here instead.
    windowDrop = WindowDropService(binaryMessenger: binaryMessenger)

    // Render-state snapshots for windows that stop painting (#1346).
    RenderDiagnostics.shared.attach(binaryMessenger: binaryMessenger)

    RegisterGeneratedPlugins(registry: registry)
  }

  /// `os_proc_available_memory` is not exposed by Swift's Darwin module map.
  /// Resolve the documented libSystem function dynamically so the app can use
  /// its advisory per-process headroom without a private API or helper plugin.
  private static func availableProcessMemory() -> UInt64? {
    guard let handle = dlopen(nil, RTLD_NOW) else { return nil }
    defer { dlclose(handle) }
    guard let symbol = dlsym(handle, "os_proc_available_memory") else {
      return nil
    }
    typealias AvailableMemory = @convention(c) () -> UInt
    let function = unsafeBitCast(symbol, to: AvailableMemory.self)
    let bytes = function()
    return bytes > 0 ? UInt64(bytes) : nil
  }

  private func readImageFromClipboard() -> FlutterStandardTypedData? {
    let pasteboard = NSPasteboard.general
    if let data = pasteboard.data(forType: .png) {
      return FlutterStandardTypedData(bytes: data)
    }
    if let data = pasteboard.data(forType: NSPasteboard.PasteboardType("public.jpeg")) {
      return FlutterStandardTypedData(bytes: data)
    }
    if let data = pasteboard.data(forType: .tiff),
       let converted = pngData(fromTiff: data) {
      return FlutterStandardTypedData(bytes: converted)
    }
    if let image = NSImage(pasteboard: pasteboard),
       let tiff = image.tiffRepresentation,
       let converted = pngData(fromTiff: tiff) {
      return FlutterStandardTypedData(bytes: converted)
    }
    return nil
  }

  private func createBookmark(path: String, result: @escaping FlutterResult) {
    fileAccess.perform(errorCode: "bookmark_failed", result: result) {
      let url = URL(fileURLWithPath: path)
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let data = try url.bookmarkData(
        options: [.withSecurityScope],
        includingResourceValuesForKeys: nil,
        relativeTo: nil)
      return FlutterStandardTypedData(bytes: data)
    }
  }

  private func resolveBookmarkedURL(_ bookmark: String) throws -> URL {
    guard let data = Data(base64Encoded: bookmark) else {
      throw NSError(
        domain: "DartPdfFileAccess",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "Invalid bookmark data"])
    }
    var stale = false
    return try URL(
      resolvingBookmarkData: data,
      options: [.withSecurityScope],
      relativeTo: nil,
      bookmarkDataIsStale: &stale)
  }

  private func readFile(bookmark: String, result: @escaping FlutterResult) {
    fileAccess.perform(errorCode: "read_failed", result: result) {
      let url = try self.resolveBookmarkedURL(bookmark)
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let data = try Data(contentsOf: url)
      return FlutterStandardTypedData(bytes: data)
    }
  }

  /// The byte length of a bookmarked file, for the progressive/ranged loader.
  private func fileLength(bookmark: String, result: @escaping FlutterResult) {
    fileAccess.perform(errorCode: "length_failed", result: result) {
      let url = try self.resolveBookmarkedURL(bookmark)
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let values = try url.resourceValues(forKeys: [.fileSizeKey])
      return values.fileSize ?? 0
    }
  }

  /// Reads `length` bytes starting at `offset` from a bookmarked file. Lets the
  /// progressive loader (and the background full read) pull only the ranges it
  /// needs from a sandboxed / cloud-synced file without slurping the whole
  /// thing - the security scope is reactivated per call and released right
  /// after, so no handle or scope leaks between reads. A short read near EOF
  /// returns fewer bytes; an offset past EOF returns an empty list.
  private func readFileRange(
    bookmark: String, offset: Int, length: Int,
    result: @escaping FlutterResult
  ) {
    fileAccess.perform(errorCode: "read_failed", result: result) {
      let url = try self.resolveBookmarkedURL(bookmark)
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let data = try FileRangeReader.read(
        url: url, offset: offset, length: length)
      return FlutterStandardTypedData(bytes: data)
    }
  }

  private func writeFile(
    bookmark: String, bytes: Data, result: @escaping FlutterResult
  ) {
    fileAccess.perform(errorCode: "write_failed", result: result) {
      let url = try self.resolveBookmarkedURL(bookmark)
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      try bytes.write(to: url, options: .atomic)
      return true
    }
  }

  /// Reveals a selected document without asking the sandbox for access to its
  /// parent directory. That distinction matters for File Provider locations:
  /// an NSOpenPanel grant covers the OneDrive file but not the folder that
  /// contains it. Keep the file's security scope active while Finder accepts
  /// the reveal request.
  private func revealFile(
    path: String, bookmark: String?, result: @escaping FlutterResult
  ) {
    fileAccess.perform(errorCode: "reveal_failed", result: result) {
      let url: URL
      if let bookmark, !bookmark.isEmpty {
        // A stale/corrupt bookmark should not block a path that is still
        // reachable through the current session or a broader entitlement.
        url = (try? self.resolveBookmarkedURL(bookmark))
          ?? URL(fileURLWithPath: path)
      } else {
        url = URL(fileURLWithPath: path)
      }
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      DispatchQueue.main.sync {
        NSWorkspace.shared.activateFileViewerSelecting([url])
      }
      return true
    }
  }

  private func pngData(fromTiff data: Data) -> Data? {
    guard let bitmap = NSBitmapImageRep(data: data) else {
      return nil
    }
    return bitmap.representation(using: .png, properties: [:])
  }
}
