import Flutter
import UIKit
import UniformTypeIdentifiers

/// Receives PDFs opened in the app - "Open in…", the share sheet, the Files
/// browser - and forwards them to the Dart `IncomingFileService`. The iOS
/// template is scene-based, so file URLs arrive here rather than in the
/// AppDelegate.
class SceneDelegate: FlutterSceneDelegate {
  private var channel: FlutterMethodChannel?

  /// Files received before Dart was listening (cold start), handed over once
  /// it calls `getInitialFile`.
  private var pending: [[String: Any]] = []

  /// True once Dart has installed its `openFile` handler and called
  /// `getInitialFile`. Files pushed over the channel before then can be lost.
  private var dartIncomingReady = false

  /// Reads files other apps hand over. Separate from `fileIoQueue` so a slow
  /// iCloud download doesn't hold up the reads of a document already open.
  private let incomingQueue = DispatchQueue(
    label: "dev.milanko.dartpdf.incomingfile", qos: .userInitiated)

  private var pencilChannel: FlutterMethodChannel?
  private var pencilInteraction: AnyObject?
  private var imageClipboardChannel: FlutterMethodChannel?
  private var mobileFileChannel: FlutterMethodChannel?
  private var memoryChannel: FlutterMethodChannel?

  /// The in-flight `pickDocuments` reply, held while the document picker is up
  /// (its result arrives asynchronously via the picker delegate).
  private var pendingPick: FlutterResult?

  /// Serializes the (potentially large) ranged reads off the platform thread.
  private let fileIoQueue = DispatchQueue(label: "dev.milanko.dartpdf.mobilefile")

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    setupChannel()
    setupImageClipboardChannel()
    setupMobileFileChannel()
    setupMemoryChannel()
    setupPencilInteraction()
    handle(connectionOptions.urlContexts)
  }

  private func setupMemoryChannel() {
    guard memoryChannel == nil,
      let controller = window?.rootViewController as? FlutterViewController
    else { return }
    let ch = FlutterMethodChannel(
      name: "dev.milanko.dartpdf/memory",
      binaryMessenger: controller.binaryMessenger)
    ch.setMethodCallHandler { (call, result) in
      guard call.method == "snapshot" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result([
        "physicalBytes": Int64(ProcessInfo.processInfo.physicalMemory),
        // Apple's advisory per-app headroom. Unlike system free memory this
        // follows the current jetsam limit and can change over the app life.
        "availableBytes": Int64(os_proc_available_memory()),
        "lowMemory": false,
      ])
    }
    memoryChannel = ch
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    handle(URLContexts)
  }

  private func setupChannel() {
    guard channel == nil,
      let controller = window?.rootViewController as? FlutterViewController
    else { return }
    let ch = FlutterMethodChannel(
      name: "dev.milanko.dartpdf/incoming",
      binaryMessenger: controller.binaryMessenger)
    ch.setMethodCallHandler { [weak self] (call, result) in
      if call.method == "getInitialFile" {
        result(self?.takeInitialFile())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    channel = ch
  }

  private func setupImageClipboardChannel() {
    guard imageClipboardChannel == nil,
      let controller = window?.rootViewController as? FlutterViewController
    else { return }
    let ch = FlutterMethodChannel(
      name: "dev.milanko.dartpdf/image_clipboard",
      binaryMessenger: controller.binaryMessenger)
    ch.setMethodCallHandler { (call, result) in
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
      UIPasteboard.general.setData(typed.data, forPasteboardType: "public.png")
      result(true)
    }
    imageClipboardChannel = ch
  }

  /// Reference-based open (#364): a custom picker in `.open` mode that keeps a
  /// security-scoped URL to the *original* file instead of importing a copy,
  /// plus coordinated ranged reads over that URL so a large iCloud/OneDrive PDF
  /// can first-paint before the whole file downloads. iOS File Provider serves
  /// the requested byte ranges on demand.
  private func setupMobileFileChannel() {
    guard mobileFileChannel == nil,
      let controller = window?.rootViewController as? FlutterViewController
    else { return }
    let ch = FlutterMethodChannel(
      name: "dev.milanko.dartpdf/mobile_file",
      binaryMessenger: controller.binaryMessenger)
    ch.setMethodCallHandler { [weak self] (call, result) in
      self?.handleMobileFile(call, result)
    }
    mobileFileChannel = ch
  }

  private func handleMobileFile(
    _ call: FlutterMethodCall, _ result: @escaping FlutterResult
  ) {
    switch call.method {
    case "pickDocuments":
      presentOpenPicker(result)
    case "probeSeekable":
      guard let token = (call.arguments as? [String: Any])?["token"] as? String
      else {
        result(FlutterError(code: "bad_args", message: "probeSeekable expects a token", details: nil))
        return
      }
      fileIoQueue.async { [weak self] in
        let seekable = self?.probeSeekable(token) ?? false
        DispatchQueue.main.async { result(seekable) }
      }
    case "fileLength":
      guard let token = (call.arguments as? [String: Any])?["token"] as? String
      else {
        result(FlutterError(code: "bad_args", message: "fileLength expects a token", details: nil))
        return
      }
      fileIoQueue.async { [weak self] in
        let len = self?.fileLength(token) ?? -1
        DispatchQueue.main.async { result(len) }
      }
    case "readRange":
      guard let args = call.arguments as? [String: Any],
        let token = args["token"] as? String,
        let offset = (args["offset"] as? NSNumber)?.int64Value,
        let length = (args["length"] as? NSNumber)?.intValue
      else {
        result(FlutterError(code: "bad_args", message: "readRange expects token/offset/length", details: nil))
        return
      }
      fileIoQueue.async { [weak self] in
        let data = self?.readRange(token, offset: offset, length: length)
        DispatchQueue.main.async {
          if let data = data {
            result(FlutterStandardTypedData(bytes: data))
          } else {
            result(FlutterError(code: "read_failed", message: "range read failed", details: nil))
          }
        }
      }
    case "writeUri":
      guard let args = call.arguments as? [String: Any],
        let token = args["token"] as? String,
        let bytes = args["bytes"] as? FlutterStandardTypedData
      else {
        result(FlutterError(code: "bad_args", message: "writeUri expects token/bytes", details: nil))
        return
      }
      fileIoQueue.async { [weak self] in
        guard let self = self else { return }
        let outcome = self.writeWhole(token, data: bytes.data)
        DispatchQueue.main.async {
          switch outcome {
          case .failure(let reason):
            result(FlutterError(code: "write_failed", message: reason, details: nil))
          case .success(let refreshed?):
            // A refreshed bookmark replaces the stale one Dart holds.
            result(refreshed)
          case .success(nil):
            result(true)
          }
        }
      }
    case "readUri":
      guard let token = (call.arguments as? [String: Any])?["token"] as? String
      else {
        result(FlutterError(code: "bad_args", message: "readUri expects a token", details: nil))
        return
      }
      fileIoQueue.async { [weak self] in
        let data = self?.readWhole(token)
        DispatchQueue.main.async {
          if let data = data {
            result(FlutterStandardTypedData(bytes: data))
          } else {
            result(FlutterError(code: "read_failed", message: "read failed", details: nil))
          }
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Presents the document picker in `.open` mode so the returned URL is a
  /// security-scoped reference to the original file, not an imported copy.
  private func presentOpenPicker(_ result: @escaping FlutterResult) {
    guard pendingPick == nil else {
      result(FlutterError(code: "busy", message: "A document picker is already open", details: nil))
      return
    }
    guard let root = window?.rootViewController else {
      result(FlutterError(code: "no_window", message: "No root view controller", details: nil))
      return
    }
    let picker: UIDocumentPickerViewController
    if #available(iOS 14.0, *) {
      picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf, .png, .jpeg])
    } else {
      picker = UIDocumentPickerViewController(documentTypes: ["com.adobe.pdf", "public.png", "public.jpeg"], in: .open)
    }
    picker.allowsMultipleSelection = true
    picker.delegate = self
    pendingPick = result
    root.present(picker, animated: true)
  }

  /// Builds the Dart-side descriptor for a picked URL: a base64 security-scoped
  /// bookmark [token], display name and length. Returns nil when a bookmark
  /// can't be minted (the URL is then unusable by range).
  ///
  /// Metadata only. A coordinated read of a File Provider item (iCloud,
  /// OneDrive) downloads the whole file first, and the app shows nothing until
  /// this reply lands - so the seekability probe is left to Dart
  /// (`probeSeekable`), which asks once the file's loading tab is on screen.
  fileprivate func describePickedURL(_ url: URL) -> [String: Any]? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let bookmark = try? url.bookmarkData() else { return nil }
    let token = bookmark.base64EncodedString()
    let values = try? url.resourceValues(forKeys: [
      .fileSizeKey, .isUbiquitousItemKey, .ubiquitousItemContainerDisplayNameKey,
      .isWritableKey,
    ])
    let size = values?.fileSize ?? -1
    // Apple doesn't expose a third-party File Provider's display name from a
    // picked URL. iCloud does expose its container label; keep the fallback
    // deliberately generic rather than leaking any part of the URL/bookmark.
    let provider = values?.ubiquitousItemContainerDisplayName
      ?? ((values?.isUbiquitousItem ?? false) ? "iCloud" : "ios-file-provider")
    return [
      "token": token,
      "name": url.lastPathComponent,
      "length": size,
      "provider": provider,
      // Save writes back into the picked file (#1304) only when the provider
      // says it's writable; a read-only File Provider keeps sharing a copy.
      // `.open` mode's security scope itself grants read/write.
      "writable": values?.isWritable ?? false,
    ]
  }

  /// Resolves a base64 bookmark [token] back to its security-scoped URL.
  private func resolveToken(_ token: String) -> URL? {
    return resolveTokenNotingStale(token)?.url
  }

  /// [resolveToken], also reporting whether the bookmark is stale: the file
  /// moved or was renamed, or the volume changed. A stale bookmark still
  /// resolves, but it should be re-minted before it stops resolving.
  private func resolveTokenNotingStale(_ token: String) -> (url: URL, stale: Bool)? {
    guard let data = Data(base64Encoded: token) else { return nil }
    var stale = false
    guard
      let url = try? URL(
        resolvingBookmarkData: data, options: [], relativeTo: nil,
        bookmarkDataIsStale: &stale)
    else { return nil }
    return (url, stale)
  }

  private func probeSeekable(_ token: String) -> Bool {
    guard let url = resolveToken(token) else { return false }
    return probeSeekableURL(url)
  }

  private func probeSeekableURL(_ url: URL) -> Bool {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var ok = false
    var coordError: NSError?
    NSFileCoordinator().coordinate(
      readingItemAt: url, options: [], error: &coordError
    ) { readURL in
      guard let handle = try? FileHandle(forReadingFrom: readURL) else { return }
      defer { try? handle.close() }
      // A resolvable, openable file is seekable; a genuinely non-seekable
      // source can't be opened by FileHandle at all.
      ok = true
    }
    return ok
  }

  private func fileLength(_ token: String) -> Int {
    guard let url = resolveToken(token) else { return -1 }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var size = -1
    var coordError: NSError?
    NSFileCoordinator().coordinate(
      readingItemAt: url, options: [], error: &coordError
    ) { readURL in
      size = (try? readURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
    }
    return size
  }

  /// Reads `[offset, offset+length)` from the token's file through a coordinated
  /// read, letting the File Provider fetch just that range. `FileRangeReader`
  /// rather than `FileHandle`: `readData(ofLength:)` raises an Objective-C
  /// exception when a read fails (a provider going offline), which Swift can't
  /// catch, so the app would abort.
  private func readRange(_ token: String, offset: Int64, length: Int) -> Data? {
    guard let url = resolveToken(token) else { return nil }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var result: Data?
    var coordError: NSError?
    NSFileCoordinator().coordinate(
      readingItemAt: url, options: [], error: &coordError
    ) { readURL in
      result = try? FileRangeReader.read(
        url: readURL, offset: Int(offset), length: length)
    }
    return result
  }

  /// What `writeWhole` reports back to the `writeUri` handler.
  private enum WriteOutcome {
    /// Written; carries a refreshed base64 bookmark when the old one was stale.
    case success(String?)
    /// Not written, with the reason.
    case failure(String)
  }

  /// Replaces the token's file with [data] - Save writing a picked document
  /// back in place (#1304). A coordinated write (`.forReplacing`) so iCloud and
  /// other File Providers see the change and sync it. Deliberately not
  /// `.atomic`: an atomic write renames a sibling temp file into place, and
  /// the picker's security scope covers this one file, not its folder.
  ///
  /// When the bookmark has gone stale (the file was moved or renamed since it
  /// was picked), a fresh one is minted after the write, while the security
  /// scope is still held, and returned. The Dart side swaps it in wherever the
  /// old token was stored, so the save destination keeps resolving.
  private func writeWhole(_ token: String, data: Data) -> WriteOutcome {
    guard let resolved = resolveTokenNotingStale(token) else {
      return .failure("bookmark unresolvable")
    }
    let url = resolved.url
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var failure: String?
    var coordError: NSError?
    NSFileCoordinator().coordinate(
      writingItemAt: url, options: .forReplacing, error: &coordError
    ) { writeURL in
      do {
        try data.write(to: writeURL)
      } catch {
        failure = error.localizedDescription
      }
    }
    if let coordError = coordError { return .failure(coordError.localizedDescription) }
    if let failure = failure { return .failure(failure) }
    // The write already succeeded; failing to re-mint just keeps the old token.
    guard resolved.stale, let fresh = try? url.bookmarkData() else {
      return .success(nil)
    }
    return .success(fresh.base64EncodedString())
  }

  /// Reads the token's whole file through a coordinated read - how a document
  /// that saves in place reopens from the file itself (see `writeWhole`).
  private func readWhole(_ token: String) -> Data? {
    guard let url = resolveToken(token) else { return nil }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    var result: Data?
    var coordError: NSError?
    NSFileCoordinator().coordinate(
      readingItemAt: url, options: [], error: &coordError
    ) { readURL in
      result = try? Data(contentsOf: readURL)
    }
    return result
  }

  /// Wires the Apple Pencil's hardware double-tap to the Dart side. Flutter
  /// exposes no event for it, so we register a `UIPencilInteraction` on the
  /// Flutter view and forward each gesture over the shared method channel;
  /// the editor toggles its eraser (see `PdfPencilInteraction` in
  /// dart_pdf_editor). This template is scene-based, so - like the file
  /// channel above - the gesture is installed here, not in the AppDelegate
  /// (whose `applicationDidBecomeActive` is never called under the scene
  /// lifecycle).
  private func setupPencilInteraction() {
    guard #available(iOS 12.1, *) else { return }
    guard pencilInteraction == nil,
      let controller = window?.rootViewController as? FlutterViewController
    else { return }
    let ch = FlutterMethodChannel(
      name: "dart_pdf_editor/pencil",
      binaryMessenger: controller.binaryMessenger)
    let interaction = UIPencilInteraction()
    interaction.delegate = self
    controller.view.addInteraction(interaction)
    pencilChannel = ch
    pencilInteraction = interaction
  }

  /// Reads each file off the main thread, then delivers it. The app opens
  /// documents in place, so a file can be an iCloud placeholder that downloads
  /// on first read. Waiting for that on the main thread freezes the app, and
  /// iOS terminates an app that takes too long to launch.
  private func handle(_ contexts: Set<UIOpenURLContext>) {
    for url in contexts.map(\.url) {
      incomingQueue.async { [weak self] in
        guard let payload = Self.readPayload(url) else { return }
        DispatchQueue.main.async { self?.deliver(payload) }
      }
    }
  }

  private func deliver(_ payload: [String: Any]) {
    guard dartIncomingReady, let channel = channel else {
      pending.append(payload)
      return
    }
    channel.invokeMethod("openFile", arguments: payload)
  }

  /// Marks Dart ready and returns the first file queued before then. Any others
  /// follow as `openFile` calls, after this reply.
  private func takeInitialFile() -> [String: Any]? {
    dartIncomingReady = true
    guard !pending.isEmpty else { return nil }
    let first = pending.removeFirst()
    let rest = pending
    pending.removeAll()
    DispatchQueue.main.async { [weak self] in
      rest.forEach { self?.deliver($0) }
    }
    return first
  }

  /// Reads a (possibly security-scoped) file URL into a Dart-friendly payload.
  private static func readPayload(_ url: URL) -> [String: Any]? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url) else { return nil }
    return [
      "name": url.lastPathComponent,
      "bytes": FlutterStandardTypedData(bytes: data),
    ]
  }
}

extension SceneDelegate: UIDocumentPickerDelegate {
  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    let reply = pendingPick
    pendingPick = nil
    guard let reply = reply else { return }
    fileIoQueue.async { [weak self] in
      let entries = urls.compactMap { self?.describePickedURL($0) }
      DispatchQueue.main.async { reply(entries) }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let reply = pendingPick
    pendingPick = nil
    // An empty list means the user backed out, distinct from an error.
    reply?([])
  }
}

@available(iOS 12.1, *)
extension SceneDelegate: UIPencilInteractionDelegate {
  func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
    // Forward the user's Settings → Apple Pencil choice so the Dart side
    // honors it (notably "Off"); the runner doesn't decide the action.
    pencilChannel?.invokeMethod(
      "pencilDoubleTap",
      arguments: ["preferredAction": preferredActionName()])
  }

  private func preferredActionName() -> String {
    switch UIPencilInteraction.preferredTapAction {
    case .ignore: return "ignore"
    case .switchEraser: return "switchEraser"
    case .switchPrevious: return "switchPrevious"
    case .showColorPalette: return "showColorPalette"
    @unknown default: return "unspecified"
    }
  }
}
