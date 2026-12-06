import Darwin
import Dispatch
import FlutterMacOS
import Foundation

/// Monitors macOS memory headroom, process physical footprint, and kernel
/// memory-pressure notifications.
///
/// Why this exists instead of relying on FlutterMacOS or `os_proc_available_memory`:
/// 1. `os_proc_available_memory()` is an iOS Jetsam API and always returns 0 on
///    macOS, leaving the Dart adaptive budgeter with no headroom signal.
/// 2. `FlutterMacOS.framework` does not subscribe to
///    `DISPATCH_SOURCE_TYPE_MEMORYPRESSURE`, so `didHaveMemoryPressure()` never
///    fires on macOS as RAM and swap fill up.
/// 3. `ProcessInfo.currentRss` drops as macOS compresses or swaps a background
///    app's pages, hiding its real `phys_footprint` right before macOS pauses it
///    with `PROC_FLAG_PA_SUSP`.
final class MacMemoryMonitor {
  /// Minimum available-memory floor matching the Windows/Linux probes
  /// (`max(256 MiB, 5% of physical RAM)`).
  static let lowMemoryFloorBytes: UInt64 = 256 * 1024 * 1024

  /// Kernel `NOTE_MEMORYSTATUS_PRESSURE_WARN` value from
  /// `kern.memorystatus_vm_pressure_level`.
  static let kernelPressureWarnLevel: Int32 = 2

  private let lock = NSLock()
  private var _dispatchPressureActive = false
  private var pressureSource: DispatchSourceMemoryPressure?
  private var systemChannel: FlutterBasicMessageChannel?
  private var onPressureEvent: (() -> Void)?

  var isDispatchPressureActive: Bool {
    lock.lock()
    defer { lock.unlock() }
    return _dispatchPressureActive
  }

  /// Starts listening for macOS memory-pressure events and forwards warning /
  /// critical transitions to Flutter's `flutter/system` channel so every
  /// `WidgetsBindingObserver.didHaveMemoryPressure()` observer and Flutter's
  /// `ImageCache` react immediately.
  func start(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterBasicMessageChannel(
      name: "flutter/system",
      binaryMessenger: binaryMessenger,
      codec: FlutterJSONMessageCodec.sharedInstance())
    start(
      onPressure: { [weak self] in
        self?.systemChannel?.sendMessage(["type": "memoryPressure"])
      },
      retainChannel: channel)
  }

  /// Internal entry point that lets unit tests observe pressure callbacks
  /// without a live FlutterEngine.
  func start(
    onPressure: @escaping () -> Void,
    retainChannel: FlutterBasicMessageChannel? = nil
  ) {
    stop()
    systemChannel = retainChannel
    onPressureEvent = onPressure

    let source = DispatchSource.makeMemoryPressureSource(
      eventMask: [.normal, .warning, .critical],
      queue: .main)
    source.setEventHandler { [weak self, weak source] in
      guard let self, let source else { return }
      self.handlePressureEvent(source.data)
    }
    pressureSource = source
    source.resume()
  }

  func stop() {
    pressureSource?.cancel()
    pressureSource = nil
    systemChannel = nil
    onPressureEvent = nil
    lock.lock()
    _dispatchPressureActive = false
    lock.unlock()
  }

  deinit {
    stop()
  }

  /// Handles one `DispatchSource.MemoryPressureEvent` mask (exposed for tests).
  func handlePressureEvent(_ event: DispatchSource.MemoryPressureEvent) {
    let pressured = event.contains(.warning) || event.contains(.critical)
    lock.lock()
    _dispatchPressureActive = pressured
    let callback = onPressureEvent
    lock.unlock()
    if pressured {
      callback?()
    }
  }

  /// Builds the `dev.milanko.dartpdf/memory` snapshot payload for macOS.
  func snapshot() -> [String: Any] {
    let physical = ProcessInfo.processInfo.physicalMemory
    let available = Self.readAvailableBytes(physicalBytes: physical)
    let footprint = Self.readPhysicalFootprintBytes()
    let kernelPressure = Self.readKernelPressureLevel()
    return Self.buildSnapshot(
      physicalBytes: physical,
      availableBytes: available,
      processFootprintBytes: footprint,
      dispatchPressureActive: isDispatchPressureActive,
      kernelPressureLevel: kernelPressure)
  }

  /// Pure snapshot assembly helper so threshold logic can be unit-tested.
  static func buildSnapshot(
    physicalBytes: UInt64,
    availableBytes: UInt64?,
    processFootprintBytes: UInt64?,
    dispatchPressureActive: Bool,
    kernelPressureLevel: Int32?
  ) -> [String: Any] {
    let lowMemory = isLowMemory(
      physicalBytes: physicalBytes,
      availableBytes: availableBytes,
      dispatchPressureActive: dispatchPressureActive,
      kernelPressureLevel: kernelPressureLevel)
    var payload: [String: Any] = [
      "physicalBytes": Int64(clamping: physicalBytes),
      "lowMemory": lowMemory,
    ]
    if let availableBytes, availableBytes > 0 {
      payload["availableBytes"] = Int64(clamping: availableBytes)
    }
    if let processFootprintBytes, processFootprintBytes > 0 {
      payload["processRssBytes"] = Int64(clamping: processFootprintBytes)
    }
    return payload
  }

  static func isLowMemory(
    physicalBytes: UInt64,
    availableBytes: UInt64?,
    dispatchPressureActive: Bool,
    kernelPressureLevel: Int32?
  ) -> Bool {
    if dispatchPressureActive { return true }
    if let level = kernelPressureLevel, level >= kernelPressureWarnLevel {
      return true
    }
    if let availableBytes, physicalBytes > 0 {
      let fivePercent = physicalBytes / 20
      let threshold = max(lowMemoryFloorBytes, fivePercent)
      if availableBytes < threshold { return true }
    }
    return false
  }

  /// Estimates system memory macOS can reclaim without compressing or swapping
  /// anonymous pages: free (which already includes speculative) + file-backed
  /// cache (`external_page_count`) + purgeable pages.
  static func readAvailableBytes(physicalBytes: UInt64) -> UInt64? {
    let hostPort = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, hostPort) }

    var pageSize: vm_size_t = 0
    guard host_page_size(hostPort, &pageSize) == KERN_SUCCESS,
          pageSize > 0 else {
      return nil
    }
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(
      MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
    let result: kern_return_t = withUnsafeMutablePointer(to: &stats) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
        host_statistics64(hostPort, HOST_VM_INFO64, rebound, &count)
      }
    }
    guard result == KERN_SUCCESS else { return nil }
    // `free_count` already accounts for `speculative_count` (mach/vm_statistics.h).
    let reclaimablePages =
      UInt64(stats.free_count)
      + UInt64(stats.external_page_count)
      + UInt64(stats.purgeable_count)
    let (bytes, overflow) = reclaimablePages.multipliedReportingOverflow(
      by: UInt64(pageSize))
    if overflow { return physicalBytes }
    return physicalBytes > 0 ? min(bytes, physicalBytes) : bytes
  }

  /// Returns this process's Mach `phys_footprint` (dirty + compressed +
  /// swapped anonymous memory — the figure Activity Monitor and Jetsam use).
  static func readPhysicalFootprintBytes() -> UInt64? {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
    let result: kern_return_t = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
      }
    }
    guard result == KERN_SUCCESS, info.phys_footprint > 0 else { return nil }
    return UInt64(info.phys_footprint)
  }

  /// Reads `kern.memorystatus_vm_pressure_level` (1=normal, 2=warn, 4=critical)
  /// when permitted by the sandbox, returning `nil` if unavailable.
  static func readKernelPressureLevel() -> Int32? {
    var level: Int32 = 0
    var size = MemoryLayout<Int32>.size
    guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0,
          level > 0 else {
      return nil
    }
    return level
  }
}
