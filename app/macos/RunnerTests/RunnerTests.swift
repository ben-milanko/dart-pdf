import Cocoa
import Darwin
import FlutterMacOS
import XCTest

class RunnerTests: XCTestCase {

  func testWindowingBootstrapIsEnabledByDefault() {
    XCTAssertTrue(DartPdfWindowingBootstrap.isEnabled)
  }

  func testFileRangeReaderReturnsRequestedBytesAndShortReadsAtEOF() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("fixture.pdf")
    try Data((0..<10).map(UInt8.init)).write(to: file)

    XCTAssertEqual(
      try FileRangeReader.read(url: file, offset: 3, length: 4),
      Data([3, 4, 5, 6]))
    XCTAssertEqual(
      try FileRangeReader.read(url: file, offset: 8, length: 8),
      Data([8, 9]))
    XCTAssertEqual(
      try FileRangeReader.read(url: file, offset: 20, length: 8),
      Data())
  }

  func testFileRangeReaderClampsNegativeAndEmptyRanges() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("fixture.pdf")
    try Data([1, 2, 3]).write(to: file)

    XCTAssertEqual(
      try FileRangeReader.read(url: file, offset: -5, length: 2),
      Data([1, 2]))
    XCTAssertEqual(
      try FileRangeReader.read(url: file, offset: 0, length: -1),
      Data())
  }

  func testFileRangeReaderThrowsSwiftErrorForReadFailure() throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    XCTAssertThrowsError(
      try FileRangeReader.read(url: directory, offset: 0, length: 1)
    ) { error in
      guard let readError = error as? FileRangeReadError else {
        return XCTFail("Expected FileRangeReadError, got \(error)")
      }
      XCTAssertEqual(readError.operation, "read")
      XCTAssertEqual(readError.code, EISDIR)
      XCTAssertEqual(readError.offset, 0)
      XCTAssertEqual(readError.length, 1)
    }
  }

  func testMacMemoryMonitorLiveSnapshotReportsHeadroomAndFootprint() {
    let monitor = MacMemoryMonitor()
    let snapshot = monitor.snapshot()

    let physical = snapshot["physicalBytes"] as? Int64 ?? 0
    let available = snapshot["availableBytes"] as? Int64 ?? 0
    let footprint = snapshot["processRssBytes"] as? Int64 ?? 0
    XCTAssertGreaterThan(physical, 0)
    XCTAssertGreaterThan(available, 0)
    XCTAssertLessThanOrEqual(available, physical)
    XCTAssertGreaterThan(footprint, 0)
    XCTAssertNotNil(snapshot["lowMemory"] as? Bool)
  }

  func testMacMemoryMonitorLowMemoryThresholds() {
    let gb: UInt64 = 1024 * 1024 * 1024
    let mb: UInt64 = 1024 * 1024
    let ram = 16 * gb

    XCTAssertFalse(MacMemoryMonitor.isLowMemory(
      physicalBytes: ram,
      availableBytes: 4 * gb,
      dispatchPressureActive: false,
      kernelPressureLevel: 1))

    // Below 5% of 16 GiB (~819 MiB) triggers lowMemory even without pressure signal.
    XCTAssertTrue(MacMemoryMonitor.isLowMemory(
      physicalBytes: ram,
      availableBytes: 512 * mb,
      dispatchPressureActive: false,
      kernelPressureLevel: 1))

    // Kernel warn (2) or critical (4) triggers lowMemory regardless of availableBytes.
    XCTAssertTrue(MacMemoryMonitor.isLowMemory(
      physicalBytes: ram,
      availableBytes: 8 * gb,
      dispatchPressureActive: false,
      kernelPressureLevel: 2))

    // Active DispatchSource warning/critical triggers lowMemory.
    XCTAssertTrue(MacMemoryMonitor.isLowMemory(
      physicalBytes: ram,
      availableBytes: 8 * gb,
      dispatchPressureActive: true,
      kernelPressureLevel: 1))
  }

  func testMacMemoryMonitorPressureEventForwardingAndReset() {
    let monitor = MacMemoryMonitor()
    var callbacks = 0
    monitor.start(onPressure: { callbacks += 1 })
    defer { monitor.stop() }

    XCTAssertFalse(monitor.isDispatchPressureActive)

    monitor.handlePressureEvent(.warning)
    XCTAssertTrue(monitor.isDispatchPressureActive)
    XCTAssertEqual(callbacks, 1)

    monitor.handlePressureEvent(.critical)
    XCTAssertTrue(monitor.isDispatchPressureActive)
    XCTAssertEqual(callbacks, 2)

    monitor.handlePressureEvent(.normal)
    XCTAssertFalse(monitor.isDispatchPressureActive)
    XCTAssertEqual(callbacks, 2)
  }

  private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true)
    return directory
  }
}
