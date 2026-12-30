import ATCore
#if !os(Windows)
import CryptoKit
#endif
import Foundation

/// Low-level file rules shared by the store and sync.
enum Files {
  static func hash(_ data: Data) -> String { hex(sha256(data)) }
  private static func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }
  static func sha256(_ data: Data) -> [UInt8] {
    #if os(Windows)
    Win.sha256(data)
    #else
    Array(SHA256.hash(data: data))
    #endif
  }

  enum Kind { case missing, file, folder, link, other, unreadable }
  /// What is there, without following links.
  static func kind(_ url: URL) -> Kind {
    #if os(Windows)
    switch Win.kind(url) { case .missing: return .missing; case .file: return .file; case .folder: return .folder; case .link: return .link; case .other: return .other; case .unreadable: return .unreadable }
    #else
    var info = stat()
    guard lstat(url.path, &info) == 0 else { return errno == ENOENT || errno == ENOTDIR ? .missing : .unreadable }
    switch info.st_mode & S_IFMT { case S_IFREG: return .file; case S_IFDIR: return .folder; case S_IFLNK: return .link; default: return .other }
    #endif
  }
  /// Moves a file over another in one step. Says why when it cannot.
  static func rename(_ from: URL, over to: URL) -> String? {
    #if os(Windows)
    return Win.replace(from, over: to) ? nil : Win.lastError()
    #else
    return Darwin.rename(from.path, to.path) == 0 ? nil : String(cString: strerror(errno))
    #endif
  }

  /// Windows refuses to move or replace what a virus scanner, the search index or a cloud app is just reading, so a refusal is tried again for a second.
  static func steady<T>(_ work: () throws -> T) throws -> T {
    #if os(Windows)
    for _ in 0..<20 {
      do { return try work() } catch let e as CocoaError where e.code == .fileWriteNoPermission || e.code == .fileReadNoPermission { Thread.sleep(forTimeInterval: 0.05) }
    }
    #endif
    return try work()
  }

  /// Written to the side, flushed to disk, then renamed over the old file: a crash leaves either the old text or the new.
  static func write(_ data: Data, to url: URL, staging: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: staging, withIntermediateDirectories: true)
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let temp = staging.appendingPathComponent(UUID().uuidString)
    do {
      guard fm.createFile(atPath: temp.path, contents: nil) else { throw ATError("Could not write to \(staging.path). Check that the disk is not full or locked.") }
      let handle = try FileHandle(forWritingTo: temp)
      do {
        defer { try? handle.close() }                          // before the move: Windows will not move an open file
        try handle.write(contentsOf: data)
        try handle.synchronize()
      }
      if let why = rename(temp, over: url) { throw ATError("Could not save \(url.lastPathComponent): \(why).") }
    } catch { try? fm.removeItem(at: temp); throw error }
  }

  /// A project id is a folder name, never a path.
  static func isID(_ id: String) -> Bool {
    #if os(Windows)
    // Windows also keeps some names and characters for itself, and drops a dot or space at the end.
    if id.hasSuffix(".") || id.hasSuffix(" ") || id.contains(where: { "*?\"<>|".contains($0) }) || Win.isDevice(id) { return false }
    #endif
    return !id.isEmpty && !id.hasPrefix(".") && id.utf8.count <= 200 && !id.unicodeScalars.contains { $0 == "/" || $0 == "\\" || $0 == ":" || $0.value < 32 || $0.value == 127 }
  }

  /// Joins an untrusted relative path to a folder. Refuses absolute paths, "..", hidden names and anything that passes through a symlink.
  static func resolve(_ path: String, in root: URL) throws -> URL {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard !parts.isEmpty, parts.allSatisfy(isID) else { throw ATError("Refused an unsafe file path: \(path)") }
    var url = root
    for part in parts {
      url.appendPathComponent(part)
      if kind(url) == .link { throw ATError("Refused a path that goes through a link: \(path)") }
    }
    return url
  }

  /// nil when missing. Only ever reads ordinary files.
  static func read(_ url: URL) throws -> Data? {
    switch kind(url) {
    case .missing: return nil
    case .file: return try Data(contentsOf: url)
    case .unreadable:
      #if os(Windows)
      throw ATError("Could not read \(url.lastPathComponent): \(Win.lastError()).")
      #else
      throw ATError("Could not read \(url.lastPathComponent): \(String(cString: strerror(errno))).")
      #endif
    default: throw ATError("\(url.lastPathComponent) is not an ordinary file.")
    }
  }

  /// UTF-8, or whatever an outside editor left behind; never fails, so a draft is never hidden.
  static func text(_ data: Data) -> String {
    if let s = String(data: data, encoding: .utf8) { return s }
    if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let s = String(data: data, encoding: .utf16) { return s }
    return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1) ?? String(decoding: data, as: UTF8.self)
  }

  static func children(_ folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
  static func isFolder(_ url: URL) -> Bool { kind(url) == .folder }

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
