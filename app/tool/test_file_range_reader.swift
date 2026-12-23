// Run from app/ with swiftc macos/Runner/FileRangeReader.swift
// tool/test_file_range_reader.swift -o /tmp/test_file_range_reader && /tmp/test_file_range_reader
//
// A read that fails after the file opened (a cloud provider going offline) must
// come back as a Swift error. A directory is the portable way to get one: it
// opens, then every read fails with EISDIR.
import Foundation

@main
struct FileRangeReaderTest {
  static func main() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true)

    // Child process: the read the iOS runner used to make.
    if CommandLine.arguments.contains("--file-handle") {
      let descriptor = open(directory.path, O_RDONLY)
      _ = FileHandle(fileDescriptor: descriptor).readData(ofLength: 1)
      return
    }
    defer { try? FileManager.default.removeItem(at: directory) }

    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments = ["--file-handle"]
    child.standardError = FileHandle.nullDevice
    try child.run()
    child.waitUntilExit()
    precondition(
      child.terminationReason == .uncaughtSignal,
      "FileHandle no longer aborts on a failed read; FileRangeReader may be unnecessary")

    do {
      _ = try FileRangeReader.read(url: directory, offset: 0, length: 1)
      preconditionFailure("a failed read must throw")
    } catch let error as FileRangeReadError {
      precondition(error.code == EISDIR)
    }

    let file = directory.appendingPathComponent("range.bin")
    try Data("0123456789".utf8).write(to: file)
    let middle = try FileRangeReader.read(url: file, offset: 3, length: 4)
    precondition(middle == Data("3456".utf8))
    let tail = try FileRangeReader.read(url: file, offset: 8, length: 8)
    precondition(tail == Data("89".utf8))
    print("File range reader tests passed")
  }
}
