#if os(Windows)
import CWin
import Foundation

/// The few things the core asks of Windows, where macOS has them under other names. See windows/CWin.
public enum Win {
  /// UTF-16 with its closing zero, as Windows wants its strings.
  public static func wide<T>(_ s: String, _ body: (UnsafePointer<UInt16>) throws -> T) rethrows -> T {
    let u = Array(s.utf16) + [0]
    return try u.withUnsafeBufferPointer { try body($0.baseAddress!) }
  }
  /// A path as Windows writes it.
  public static func path(_ u: URL) -> String { u.withUnsafeFileSystemRepresentation { $0.map { String(cString: $0) } } ?? u.path }

  public enum Kind { case missing, file, folder, link, other, unreadable }
  public static func kind(_ u: URL) -> Kind {
    switch wide(path(u), cw_kind) { case 0: return .missing; case 1: return .file; case 2: return .folder; case 3: return .link; case 4: return .other; default: return .unreadable }
  }
  public static func replace(_ from: URL, over to: URL) -> Bool { wide(path(from)) { a in wide(path(to)) { cw_replace(a, $0) == 1 } } }

  /// Why the last call failed, in Windows' own words.
  public static func lastError() -> String {
    var b = [UInt16](repeating: 0, count: 512)
    let n = cw_last_error(&b, Int32(b.count))
    return String(decoding: b[..<Int(n)], as: UTF16.self).trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines))
  }
  /// CON, NUL, COM1 and the like, which are never files, whatever their extension.
  public static func isDevice(_ name: String) -> Bool {
    let n = name.prefix { $0 != "." }.trimmingCharacters(in: .whitespaces).uppercased()
    return ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$"].contains(n) || (n.count == 4 && (n.hasPrefix("COM") || n.hasPrefix("LPT")) && n.last!.isNumber)
  }
  public static func started(_ pid: UInt32) -> UInt64 { cw_process_started(pid) }

  public static func sha256(_ d: Data) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: 32)
    precondition(d.withUnsafeBytes { cw_sha256($0.baseAddress, $0.count, &out) } == 1, "Windows could not make a SHA-256 hash.")
    return out
  }
  public static func random(_ n: Int) -> [UInt8]? { var b = [UInt8](repeating: 0, count: n); return cw_random(&b, n) == 1 ? b : nil }

  // MARK: Words and sentences

  public enum Unit { case words, sentences }
  public static func pieces(_ s: NSString, _ unit: Unit) -> [NSRange] {
    let n = s.length
    guard n > 0 else { return [] }
    var text = [UInt16](repeating: 0, count: n), room = max(16, n / 3)
    s.getCharacters(&text, range: NSRange(location: 0, length: n))
    while true {
      var out = [Int32](repeating: 0, count: room * 2)
      let k = Int(cw_segments(unit == .sentences ? 1 : 0, text, Int32(n), &out, Int32(room)))
      if k <= room { return (0..<k).map { NSRange(location: Int(out[2 * $0]), length: Int(out[2 * $0 + 1] - out[2 * $0])) } }
      room = k
    }
  }
  public static func pieces(_ s: String, _ unit: Unit) -> [Range<String.Index>] { pieces(s as NSString, unit).compactMap { Range($0, in: s) } }

  /// Old text files name no encoding; this is the system's guess. nil when it does not fit.
  public static func guess(_ d: Data) -> String? {
    let b = [UInt8](d), page = cw_guess_codepage(b, Int32(min(b.count, 200_000)))
    guard page != 0 else { return nil }
    var out = [UInt16](repeating: 0, count: b.count + 1)
    let n = cw_decode(page, b, Int32(b.count), &out, Int32(out.count))
    return n > 0 ? String(decoding: out[..<Int(n)], as: UTF16.self) : nil
  }
}

// MARK: Running commands

extension Win {
  /// One command line that the started program takes apart again into exactly these arguments.
  public static func commandLine(_ words: [String]) -> String {
    words.map { w in
      if !w.isEmpty, !w.contains(where: { " \t\n\u{0B}\"".contains($0) }) { return w }
      var out = "\"", slashes = 0
      for c in w.unicodeScalars {
        if c == "\\" { slashes += 1; continue }
        out += String(repeating: "\\", count: c == "\"" ? slashes * 2 + 1 : slashes)
        slashes = 0
        out.unicodeScalars.append(c)
      }
      return out + String(repeating: "\\", count: slashes * 2) + "\""
    }.joined(separator: " ")
  }
  /// Windows does not care whether it is PATH or Path.
  public static func set(_ name: String, _ value: String?, in env: inout [String: String]) {
    for k in env.keys where k.caseInsensitiveCompare(name) == .orderedSame { env[k] = nil }
    env[name] = value
  }
  public static func get(_ name: String, in env: [String: String]) -> String? { env.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value }
  /// Finds a program by name along the PATH.
  public static func search(_ name: String) -> URL? {
    var out = [UInt16](repeating: 0, count: 2048)
    let n = wide(name) { cw_search_path($0, &out, Int32(out.count)) }
    return n > 0 ? URL(fileURLWithPath: String(decoding: out[..<Int(n)], as: UTF16.self)) : nil
  }
  public static var systemFolder: String { "\(get("SystemRoot", in: ProcessInfo.processInfo.environment) ?? "C:\\Windows")\\System32" }
  /// What Windows' own command prompt makes of a line the person wrote.
  public static func prompt(_ line: String) -> (exe: URL, line: String) {
    let exe = "\(systemFolder)\\cmd.exe"
    return (URL(fileURLWithPath: exe), "\"\(exe)\" /d /s /c \"\(line)\"")
  }

  /// A running command and everything it starts. No window shows.
  public final class Command: @unchecked Sendable {
    public struct Ended { public var status: Int32, out: Data, err: Data, stopped: Bool, late: Bool }
    private var c = cw_command()
    private let lock = NSLock()
    private var stopped = false, over = false

    public init(_ exe: URL, line: String, environment: [String: String]?, folder: URL) throws {
      var text = Array(line.utf16) + [0]
      let block: [UInt16]? = environment.map { e in e.sorted { $0.key.uppercased() < $1.key.uppercased() }.flatMap { Array("\($0.key)=\($0.value)".utf16) + [0] } + [0, 0] }
      let error = Win.wide(Win.path(exe)) { x in
        Win.wide(Win.path(folder)) { f in
          block.map { b in b.withUnsafeBufferPointer { cw_start(x, &text, $0.baseAddress, f, &c) } } ?? cw_start(x, &text, nil, f, &c)
        }
      }
      guard error == 0 else { throw ATError("\(Win.lastError()) (\(error)).") }
    }
    deinit { cw_release(&c) }

    /// Feeds it, reads it and waits. Call once, on a thread that may block.
    public func finish(_ input: Data, timeout: TimeInterval) -> Ended {
      let readers = DispatchGroup(), box = Box()
      func read(_ pipe: Int, _ add: @escaping (ArraySlice<UInt8>) -> Void) {
        readers.enter()
        Thread.detachNewThread {
          var b = [UInt8](repeating: 0, count: 65_536)
          while case let n = cw_pipe_read(pipe, &b, 65_536), n > 0 { add(b[..<Int(n)]) }
          cw_pipe_close(pipe)
          readers.leave()
        }
      }
      read(Int(c.out)) { s in box.lock.withLock { box.out.append(contentsOf: s) } }
      read(Int(c.err)) { s in box.lock.withLock { box.err.append(contentsOf: s) } }
      let pipe = c.in
      Thread.detachNewThread {
        input.withUnsafeBytes { b in
          var n = 0
          while n < b.count { let w = cw_pipe_write(pipe, b.baseAddress! + n, Int32(min(65_536, b.count - n))); if w <= 0 { break }; n += Int(w) }
        }
        cw_pipe_close(pipe)
      }
      var status: UInt32 = 1
      let late = cw_wait(&c, UInt32(min(timeout, 86_400) * 1000), &status) != 0
      cw_kill(&c)                                                     // anything it left running would hold the pipes open
      if late { _ = cw_wait(&c, 5_000, &status) }
      _ = readers.wait(timeout: .now() + 5)
      lock.lock(); over = true; let s = stopped; lock.unlock()
      return box.lock.withLock { Ended(status: Int32(bitPattern: status), out: box.out, err: box.err, stopped: s, late: late) }
    }
    /// For talking back and forth before `finish`, on a thread that may block.
    @discardableResult public func write(_ d: Data) -> Bool {
      d.withUnsafeBytes { b in
        var n = 0
        while n < b.count { let w = cw_pipe_write(c.in, b.baseAddress! + n, Int32(min(65_536, b.count - n))); if w <= 0 { return false }; n += Int(w) }
        return true
      }
    }
    public func read() -> Data? {
      var b = [UInt8](repeating: 0, count: 65_536)
      let n = cw_pipe_read(c.out, &b, 65_536)
      return n > 0 ? Data(b[..<Int(n)]) : nil
    }
    public func stop() { lock.withLock { if !over { stopped = true; cw_kill(&c) } } }
    private final class Box: @unchecked Sendable { let lock = NSLock(); var out = Data(), err = Data() }
  }
}
#endif
