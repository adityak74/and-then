import ATCore
import CryptoKit
import Foundation

/// Low-level file rules shared by the store and sync.
enum Files {
  static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

  /// Written to the side, flushed to disk, then renamed over the old file: a crash leaves either the old text or the new.
  static func write(_ data: Data, to url: URL, staging: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: staging, withIntermediateDirectories: true)
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let temp = staging.appendingPathComponent(UUID().uuidString)
    do {
      guard fm.createFile(atPath: temp.path, contents: nil) else { throw ATError("Could not write to \(staging.path). Check that the disk is not full or locked.") }
      let handle = try FileHandle(forWritingTo: temp)
      defer { try? handle.close() }
      try handle.write(contentsOf: data)
      try handle.synchronize()
      guard rename(temp.path, url.path) == 0 else { throw ATError("Could not save \(url.lastPathComponent): \(String(cString: strerror(errno))).") }
    } catch { try? fm.removeItem(at: temp); throw error }
  }

  /// A project id is a folder name, never a path.
  static func isID(_ id: String) -> Bool {
    !id.isEmpty && !id.hasPrefix(".") && id.utf8.count <= 200 && !id.unicodeScalars.contains { $0 == "/" || $0 == "\\" || $0 == ":" || $0.value < 32 || $0.value == 127 }
  }

  /// Joins an untrusted relative path to a folder. Refuses absolute paths, "..", hidden names and anything that passes through a symlink.
  static func resolve(_ path: String, in root: URL) throws -> URL {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard !parts.isEmpty, parts.allSatisfy(isID) else { throw ATError("Refused an unsafe file path: \(path)") }
    var url = root
    for part in parts {
      url.appendPathComponent(part)
      var info = stat()
      if lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFLNK { throw ATError("Refused a path that goes through a link: \(path)") }
    }
    return url
  }

  /// nil when missing. Only ever reads ordinary files.
  static func read(_ url: URL) throws -> Data? {
    var info = stat()
    guard lstat(url.path, &info) == 0 else {
      if errno == ENOENT || errno == ENOTDIR { return nil }
      throw ATError("Could not read \(url.lastPathComponent): \(String(cString: strerror(errno))).")
    }
    guard info.st_mode & S_IFMT == S_IFREG else { throw ATError("\(url.lastPathComponent) is not an ordinary file.") }
    return try Data(contentsOf: url)
  }

  /// UTF-8, or whatever an outside editor left behind; never fails, so a draft is never hidden.
  static func text(_ data: Data) -> String {
    if let s = String(data: data, encoding: .utf8) { return s }
    if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let s = String(data: data, encoding: .utf16) { return s }
    return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1) ?? String(decoding: data, as: UTF8.self)
  }

  static func children(_ folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
  static func isFolder(_ url: URL) -> Bool {
    var info = stat()
    return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
  }

  static func json<T: Encodable>(_ value: T) throws -> Data {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try e.encode(value)
  }
}

/// One lock per library folder, so the editor and sync never interleave on the same files.
final class LibraryLock: @unchecked Sendable {
  private static let registry = NSLock()
  private static var locks: [String: LibraryLock] = [:]
  static func of(_ library: URL) -> LibraryLock {
    let key = library.standardizedFileURL.resolvingSymlinksInPath().path
    return registry.withLock { if let l = locks[key] { return l }; let l = LibraryLock(); locks[key] = l; return l }
  }
  private let lock = NSRecursiveLock()
  func callAsFunction<T>(_ body: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try body() }
}
