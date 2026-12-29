import Foundation
import ATCore
#if os(Windows)
import CWin
#endif

/// Line framing and small POSIX helpers shared by the socket, its client and the MCP server.
enum Wire {
  /// Largest single message in either direction. A long novel is about 1 MB.
  static let maxMessage = 8 << 20

  static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
    data.withUnsafeBytes { p in
      var sent = 0
      while sent < p.count {
        let n = write(fd, p.baseAddress! + sent, p.count - sent)
        if n > 0 { sent += n } else if n < 0 && errno == EINTR { continue } else { return false }
      }
      return true
    }
  }

  /// One JSON object as a line, or nil when it holds something JSON cannot carry.
  static func line(_ object: [String: Any]) -> Data? {
    guard var d = json(object) else { return nil }
    d.append(10)
    return d
  }
  static func json(_ object: [String: Any]) -> Data? {
    guard JSONSerialization.isValidJSONObject(object) else { return nil }
    return try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
  }

  static func isBlank(_ line: Data) -> Bool { line.allSatisfy { $0 == 32 || $0 == 9 || $0 == 13 } }

  static func read(_ fd: Int32, _ to: UnsafeMutableRawBufferPointer) -> Int {
    #if os(Windows)
    Int(cw_read(fd, to.baseAddress, Int32(to.count)))
    #else
    Darwin.read(fd, to.baseAddress, to.count)
    #endif
  }
  private static func write(_ fd: Int32, _ from: UnsafeRawPointer, _ n: Int) -> Int {
    #if os(Windows)
    Int(cw_write(fd, from, Int32(min(n, 1 << 20))))
    #else
    Darwin.write(fd, from, n)
    #endif
  }
  static func close(_ fd: Int32) {
    #if os(Windows)
    cw_close(fd)
    #else
    Darwin.close(fd)
    #endif
  }
  static func hangUp(_ fd: Int32) {
    #if os(Windows)
    cw_shutdown(fd)
    #else
    shutdown(fd, SHUT_RDWR)
    #endif
  }
  static func timeouts(_ fd: Int32, read: Int?, write: Int?) {
    #if os(Windows)
    if let read { cw_timeout(fd, 1, Int32(read)) }
    if let write { cw_timeout(fd, 0, Int32(write)) }
    #else
    if let read { setTimeout(fd, SO_RCVTIMEO, seconds: read) }
    if let write { setTimeout(fd, SO_SNDTIMEO, seconds: write) }
    #endif
  }
  /// Whether an error from `connect` or `read` means what its name says.
  static func refused(_ e: Int32) -> Bool {
    #if os(Windows)
    e == 10061
    #else
    e == ECONNREFUSED
    #endif
  }
  /// Nobody is there: no socket, or one that nobody listens to.
  static func absent(_ e: Int32) -> Bool {
    #if os(Windows)
    [10061, 10022, 10049, 10050, 10051, 2, 3].contains(e)      // Windows is not of one mind about a socket file that is missing
    #else
    [ENOENT, ECONNREFUSED].contains(e)
    #endif
  }
  static func waitedTooLong(_ e: Int32) -> Bool {
    #if os(Windows)
    e == 10060
    #else
    e == EAGAIN
    #endif
  }
  static var lastError: Int32 {
    #if os(Windows)
    cw_error()
    #else
    errno
    #endif
  }

  #if os(Windows)
  static func why(_ e: Int32) -> String { "Windows error \(e)" }
  /// Winsock wants the path in the system's own spelling.
  static func path(_ url: URL) throws -> String {
    let p = Win.path(url)
    guard p.utf8.count < 108 else { throw ATError("The socket path is too long for Windows (\(p.utf8.count) bytes): \(p)") }
    return p
  }
  static func connect(_ url: URL) throws -> (fd: Int32, error: Int32) {
    let fd = cw_connect_local(try path(url))
    return fd >= 0 ? (fd, 0) : (-1, cw_error())
  }
  #else
  static func why(_ e: Int32) -> String { String(cString: strerror(e)) }
  static func address(_ url: URL) throws -> sockaddr_un {
    var a = sockaddr_un()
    a.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(url.path.utf8), room = MemoryLayout.size(ofValue: a.sun_path)
    guard bytes.count < room else { throw ATError("The socket path is too long for macOS (\(bytes.count) bytes): \(url.path)") }
    withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: bytes) }
    a.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    return a
  }

  /// A connected descriptor, or the errno that prevented it.
  static func connect(_ url: URL) throws -> (fd: Int32, error: Int32) {
    var a = try address(url)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return (-1, errno) }
    prepare(fd)
    let r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    guard r == 0 else { let e = errno; Darwin.close(fd); return (-1, e) }
    return (fd, 0)
  }

  static func prepare(_ fd: Int32) {
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
  }
  static func setTimeout(_ fd: Int32, _ option: Int32, seconds: Int) {
    var t = timeval(tv_sec: seconds, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, option, &t, socklen_t(MemoryLayout<timeval>.size))
  }
  #endif

  static func sentence(_ error: Error) -> String {
    let s = error.localizedDescription
    return s.isEmpty ? "And Then could not do that." : s
  }

  /// Agents name themselves. "you" is how the app signs the writer's own notes, so no agent may use it.
  static func agentName(_ raw: String?) -> String {
    let clean = String((raw ?? "").unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !CharacterSet.illegalCharacters.contains($0) })
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return clean.isEmpty || clean.lowercased() == "you" ? "An agent" : String(clean.prefix(40))
  }
}

/// Blocking reader of newline-separated messages. Never holds more than `limit` bytes of one message:
/// a longer one is reported once and then skipped up to its newline.
struct LineReader {
  enum Item { case line(Data), tooLong, end }
  let fd: Int32
  let limit: Int
  private(set) var failure: Int32 = 0
  private var chunk = [UInt8](repeating: 0, count: 65536), at = 0, filled = 0
  private var line = Data(), skipping = false

  init(fd: Int32, limit: Int = Wire.maxMessage) { self.fd = fd; self.limit = limit }

  mutating func next() -> Item {
    while true {
      if at == filled {
        let n = chunk.withUnsafeMutableBytes { Wire.read(fd, $0) }
        if n < 0 && errno == EINTR { continue }
        guard n > 0 else {
          failure = n < 0 ? Wire.lastError : 0
          defer { line = Data() }
          return line.isEmpty ? .end : .line(line)
        }
        at = 0; filled = n
      }
      let stop = chunk[at..<filled].firstIndex(of: 10)
      if !skipping { line.append(contentsOf: chunk[at..<(stop ?? filled)]) }
      at = stop.map { $0 + 1 } ?? filled
      let long = line.count > limit
      if long { line = Data() }
      if stop != nil {
        if skipping { skipping = false; continue }
        if long { return .tooLong }
        defer { line = Data() }
        return .line(line)
      }
      if long { skipping = true; return .tooLong }
    }
  }
}

/// Recent events and whoever is waiting for one. Every event has a number that only grows, across app restarts too,
/// so an agent that passes back the last `cursor` misses nothing that happened while it was working.
final class EventBus: @unchecked Sendable {
  let listeners = Listeners()
  typealias Reply = [String: Any]
  private struct Waiter { var names: Set<String>; var done: (Reply?) -> Void }
  private let lock = NSLock()
  private var recent: [(seq: Int, event: AgentEvent)] = []
  private var seq = Int(Date().timeIntervalSince1970 * 1000)
  private var waiters: [UUID: Waiter] = [:]

  func emit(_ event: AgentEvent) {
    lock.lock()
    seq += 1
    recent.append((seq, event))
    if recent.count > 256 { recent.removeFirst() }
    let hit = waiters.filter { $0.value.names.isEmpty || $0.value.names.contains(event.name.rawValue) }
    hit.keys.forEach { waiters[$0] = nil }
    let reply = Self.reply(seq, event)
    lock.unlock()
    hit.values.forEach { $0.done(reply) }
  }

  /// `{event, payload, cursor}`, or `{cursor}` after the timeout. nil only when the task was cancelled.
  func wait(names: Set<String>, after: Int?, timeout: Double) async -> Reply? {
    let id = UUID()
    return await withTaskCancellationHandler {
      await withCheckedContinuation { (c: CheckedContinuation<Reply?, Never>) in
        lock.lock()
        if let after, let old = recent.first(where: { $0.seq > after && (names.isEmpty || names.contains($0.event.name.rawValue)) }) {
          lock.unlock()
          return c.resume(returning: Self.reply(old.seq, old.event))
        }
        waiters[id] = Waiter(names: names) { c.resume(returning: $0) }
        lock.unlock()
        if Task.isCancelled { return finish(id, cancelled: true) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(id, cancelled: false) }
      }
    } onCancel: { finish(id, cancelled: true) }
  }

  private func finish(_ id: UUID, cancelled: Bool) {
    lock.lock()
    let w = waiters.removeValue(forKey: id), now = seq
    lock.unlock()
    w?.done(cancelled ? nil : ["cursor": now])
  }
  private static func reply(_ seq: Int, _ e: AgentEvent) -> Reply { ["event": e.name.rawValue, "payload": e.payload, "cursor": seq] }
}

/// Agents the writer can ask something: waiting for `writer.asked` now, or a moment ago (they come back after each event).
final class Listeners: @unchecked Sendable {
  private let lock = NSLock(), grace: TimeInterval
  private var waiting: [String: Int] = [:], last: [String: Date] = [:]
  init(grace: TimeInterval = 90) { self.grace = grace }
  func arrive(_ name: String) { lock.lock(); waiting[name, default: 0] += 1; lock.unlock() }
  func leave(_ name: String, gone: Bool) {
    lock.lock(); defer { lock.unlock() }
    waiting[name, default: 1] -= 1
    if waiting[name]! <= 0 { waiting[name] = nil }
    last[name] = gone ? nil : Date()
  }
  var names: [String] {
    lock.lock(); defer { lock.unlock() }
    last = last.filter { Date().timeIntervalSince($0.value) < grace }
    return Set(waiting.keys).union(last.keys).sorted()
  }
}
