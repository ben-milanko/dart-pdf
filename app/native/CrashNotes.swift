import Foundation
import Metal
import MetricKit
#if os(macOS)
import FlutterMacOS
#else
import Flutter
import UIKit
#endif

// MXCallStackTree exposes JSON only. Decode a projection of that tree, never
// serialize a diagnostic or payload, and never request an instruction address.
private struct CrashTree: Decodable {
  struct Stack: Decodable {
    let threadAttributed: Bool?
    let callStackRootFrames: [Frame]
  }

  struct Frame: Decodable {
    let binaryName: String?
    let offsetIntoBinaryTextSegment: UInt64?
    let subFrames: [Frame]?
  }

  let callStacks: [Stack]

  func frames() -> [[Any]] {
    guard let stack = callStacks.first(where: { $0.threadAttributed == true }) else { return [] }
    var result: [[Any]] = []
    var pending = Array(stack.callStackRootFrames.reversed())
    while result.count < 32, let frame = pending.popLast() {
      if let offset = frame.offsetIntoBinaryTextSegment, offset <= UInt32.max {
        result.append([frame.binaryName ?? "other", NSNumber(value: offset)])
      }
      if let children = frame.subFrames { pending.append(contentsOf: children.reversed()) }
    }
    return result
  }
}

final class CrashNotes: NSObject, MXMetricManagerSubscriber {
  static let shared = CrashNotes()
  private var channel: FlutterMethodChannel?
  private var subscribed = false
  private var latestEnd: TimeInterval = 0
  private let checkpoint = "crashNotes.metricKitEnd"

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "dev.milanko.dartpdf/crash_note",
                                       binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "install" else {
        result(FlutterMethodNotImplemented)
        return
      }
      #if os(macOS)
      let platform = "macOS"
      let chip = "M"
      #else
      let chip = "[AM]"
      let platform = UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS"
      #endif
      var gpu = MTLCreateSystemDefaultDevice()?.name ?? ""
      if gpu.hasSuffix(" GPU") { gpu.removeLast(4) }
      let pattern = "^Apple \(chip)[0-9]{1,2}( (Pro|Max|Ultra))?$"
      let graphics = gpu.range(of: pattern, options: .regularExpression) == nil ? "unknown" : gpu
      result(["platform": platform, "graphics": graphics])
      if !self.subscribed {
        self.subscribed = true
        MXMetricManager.shared.add(self)
      }
    }
  }

  func didReceive(_ payloads: [MXDiagnosticPayload]) {
    for payload in payloads.sorted(by: { $0.timeStampEnd > $1.timeStampEnd }) {
      guard let crash = payload.crashDiagnostics?.last,
            let tree = try? JSONDecoder().decode(
              CrashTree.self, from: crash.callStackTree.jsonRepresentation()) else { continue }
      let frames = tree.frames()
      guard !frames.isEmpty else { continue }
      let end = payload.timeStampEnd.timeIntervalSince1970
      var fields: [String: Any] = [
        "version": crash.applicationVersion,
        "build": crash.metaData.applicationBuildVersion,
        "os": crash.metaData.osVersion,
        "frames": frames,
      ]
      fields["signal"] = crash.signal
      fields["exception"] = crash.exceptionType
      DispatchQueue.main.async { [weak self, fields] in
        guard let self, end > self.latestEnd,
              end > UserDefaults.standard.double(forKey: self.checkpoint) else { return }
        self.latestEnd = end
        self.channel?.invokeMethod("diagnostic", arguments: fields) { accepted in
          if accepted as? Bool == true {
            let defaults = UserDefaults.standard
            defaults.set(max(end, defaults.double(forKey: self.checkpoint)), forKey: self.checkpoint)
          }
        }
      }
      return
    }
  }
}
