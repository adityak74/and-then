import Foundation
import ATCore
#if os(Windows)
import CWin
#endif

/// Lets agents on this Mac talk to the running app: a Unix socket only this user can open, one JSON object per line.
/// Serves `wait_for_event` itself; everything else goes to the host. Holds the host strongly until `stop()`.
public final class BridgeServer: @unchecked Sendable {
  private let socketURL: URL, host: AgentHost
  private let bus = EventBus()
  private let queue = DispatchQueue(label: "andthen.bridge.accept")
  private let lock = NSLock()
  #if os(Windows)
  private var listener: Int32?, lockHandle = -1
  #else
  private var source: DispatchSourceRead?
  private var lockFD: Int32 = -1
  private var inode: ino_t = 0
  #endif
  private var clients: [ObjectIdentifier: Connection] = [:]
  static let maxClients = 64

  public init(socket: URL = ATPaths.socket, host: AgentHost) { socketURL = socket; self.host = host }
  deinit { stop() }

  #if os(Windows)
  private var isOpen: Bool { listener != nil }
  /// Throws a plain sentence when another running copy already owns the socket. A socket left by a crash is replaced.
  public func start() throws {
    lock.lock(); defer { lock.unlock() }
    guard listener == nil else { return }
    let path = try Wire.path(socketURL)
    try FileManager.default.createDirectory(at: socketURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    // The lock file, not the socket, says who is alive: Windows lets go of it however the app ends.
    let guardian = Win.wide(path + ".lock", cw_lock_file)
    let taken = ATError("Another copy of And Then is already listening for agents. Quit it, then reopen this one.")
    guard guardian >= 0 else { throw taken }
    var ready = false
    defer { if !ready { cw_unlock_file(guardian) } }
    switch Win.kind(socketURL) {
    case .missing: break
    case .other, .unreadable:
      let probe = try Wire.connect(socketURL)
      if probe.fd >= 0 { Wire.close(probe.fd); throw taken }
      _ = Win.wide(path, cw_free_name)
    default: throw ATError("Agents cannot connect: \(path) is not a socket. Move that file away and reopen And Then.")
    }
    // The folder is inside the person's own profile, which Windows keeps closed to other users.
    let fd = cw_listen_local(path, 128)
    guard fd >= 0 else { throw ATError("Agents cannot connect: the socket at \(path) could not be opened (Windows error \(cw_error())).") }
    lockHandle = guardian; listener = fd; ready = true
    let t = Thread { [weak self] in
      while true {
        let c = cw_accept(fd, 250)
        guard let self, self.lock.withLock({ self.listener == fd }) else { if c >= 0 { Wire.close(c) }; break }
        if c >= 0 { Wire.timeouts(c, read: nil, write: 10); self.welcome(c) } else if c == -1 { usleep(100_000) }
      }
      Wire.close(fd)
    }
    t.name = "And Then agents"
    t.start()
  }
  private func usleep(_ us: UInt32) { Thread.sleep(forTimeInterval: Double(us) / 1_000_000) }

  public func stop() {
    lock.lock()
    guard listener != nil else { return lock.unlock() }
    listener = nil
    let open = Array(clients.values)
    clients = [:]
    if let p = try? Wire.path(socketURL) { _ = Win.wide(p, cw_free_name) }
    cw_unlock_file(lockHandle); lockHandle = -1
    lock.unlock()
    open.forEach { $0.hangUp() }
  }
  #else
  private var isOpen: Bool { source != nil }
  /// Throws a plain sentence when another running copy already owns the socket. A socket left by a crash is replaced.
  public func start() throws {
    lock.lock(); defer { lock.unlock() }
    guard source == nil else { return }
    var address = try Wire.address(socketURL)
    let path = socketURL.path
    try FileManager.default.createDirectory(at: socketURL.deletingLastPathComponent(), withIntermediateDirectories: true)

    // The lock file, not the socket, says who is alive: it is released by the kernel however the app ends.
    let guardFD = open(path + ".lock", O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard guardFD >= 0 else { throw ATError("Agents cannot connect: \(path).lock could not be opened (\(String(cString: strerror(errno)))).") }
    var fd: Int32 = -1, ready = false
    defer { if !ready { if fd >= 0 { close(fd) }; close(guardFD) } }
    let taken = ATError("Another copy of And Then is already listening for agents. Quit it, then reopen this one.")
    guard flock(guardFD, LOCK_EX | LOCK_NB) == 0 else { throw taken }
    var info = stat()
    if lstat(path, &info) == 0 {
      guard info.st_mode & S_IFMT == S_IFSOCK else { throw ATError("Agents cannot connect: \(path) is not a socket. Move that file away and reopen And Then.") }
      let probe = try Wire.connect(socketURL)
      if probe.fd >= 0 { Darwin.close(probe.fd); throw taken }
      unlink(path)
    }

    fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw failure() }
    Wire.prepare(fd)
    _ = fcntl(fd, F_SETFL, O_NONBLOCK)
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    guard withUnsafePointer(to: &address, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) } }) == 0 else { throw failure() }
    // Nobody can connect before listen(), so there is no moment when the socket is open to others.
    guard chmod(path, 0o600) == 0, lstat(path, &info) == 0, listen(fd, 128) == 0 else { let e = failure(); unlink(path); throw e }
    inode = info.st_ino
    lockFD = guardFD
    ready = true

    let listener = fd, s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
    s.setEventHandler { [weak self] in self?.accept(listener) }
    s.setCancelHandler { close(listener) }
    source = s
    s.resume()
  }

  public func stop() {
    lock.lock()
    guard let s = source else { return lock.unlock() }
    source = nil
    let open = Array(clients.values)
    clients = [:]
    var info = stat()
    if lstat(socketURL.path, &info) == 0, info.st_ino == inode { unlink(socketURL.path) }
    close(lockFD); lockFD = -1
    lock.unlock()
    s.cancel()
    open.forEach { $0.hangUp() }
  }
  #endif

  public func emit(_ event: AgentEvent) { bus.emit(event) }
  /// Agents listening for `writer.asked`, by display name: the ones the writer can ask from inside the app.
  public var listeningAgents: [String] { bus.listeners.names }

  #if !os(Windows)
  private func failure() -> ATError { ATError("Agents cannot connect: the socket at \(socketURL.path) could not be opened (\(String(cString: strerror(errno)))).") }

  private func accept(_ listener: Int32) {
    while true {
      let fd = Darwin.accept(listener, nil, nil)
      if fd < 0 {
        if errno == EMFILE || errno == ENFILE { usleep(100_000) }
        return
      }
      Wire.prepare(fd)
      _ = fcntl(fd, F_SETFL, 0)
      Wire.setTimeout(fd, SO_SNDTIMEO, seconds: 10)
      var uid = uid_t.max, gid = gid_t.max
      guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else { close(fd); continue }
      welcome(fd)
    }
  }
  #endif
  private func welcome(_ fd: Int32) {
    let c = Connection(fd: fd, host: host, bus: bus)
    lock.lock()
    let room = isOpen && clients.count < Self.maxClients
    if room { clients[ObjectIdentifier(c)] = c }
    lock.unlock()
    guard room else { return c.refuse("Too many agents are connected to And Then. Close one and try again.") }
    c.run { [weak self] c in
      guard let self else { return }
      self.lock.lock(); self.clients[ObjectIdentifier(c)] = nil; self.lock.unlock()
    }
  }
}

/// One client. A thread reads; each request runs in its own task; replies go out in the order they are ready.
private final class Connection: @unchecked Sendable {
  static let maxRunning = 32
  private let fd: Int32, host: AgentHost, bus: EventBus
  private let writes = DispatchQueue(label: "andthen.bridge.write")
  private let lock = NSLock()
  private var tasks: [UUID: Task<Void, Never>] = [:]
  private var gone = false

  init(fd: Int32, host: AgentHost, bus: EventBus) { self.fd = fd; self.host = host; self.bus = bus }
  deinit { Wire.close(fd) }

  func hangUp() {
    lock.lock()
    gone = true
    let running = Array(tasks.values)
    lock.unlock()
    Wire.hangUp(fd)
    running.forEach { $0.cancel() }
  }
  func refuse(_ why: String) { writes.async { self.send(["id": NSNull(), "error": why]) } }

  func run(onEnd: @escaping (Connection) -> Void) {
    let t = Thread { [self] in
      var reader = LineReader(fd: fd)
      reading: while true {
        switch reader.next() {
        case .end: break reading
        case .tooLong: complain("That message is larger than \(Wire.maxMessage >> 20) MB. Send less at once, or pass a file path.")
        case .line(let d): if !Wire.isBlank(d) { receive(d) }
        }
      }
      // End of input may be `echo ... | nc -U` waiting for its answer, or a client that has gone. Only the latter hangs up on POLLOUT.
      while running > 0, reader.failure == 0 {
        #if os(Windows)
        if cw_gone(fd) != 0 { break }
        #else
        var p = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        if poll(&p, 1, 0) > 0, Int32(p.revents) & (POLLHUP | POLLERR | POLLNVAL) != 0 { break }
        #endif
        Thread.sleep(forTimeInterval: 0.05)
      }
      writes.sync {}
      hangUp()
      onEnd(self)
    }
    t.name = "And Then agent"
    t.start()
  }

  private var running: Int { lock.lock(); defer { lock.unlock() }; return tasks.count }

  private func complain(_ why: String, id: Any = NSNull()) { writes.sync { send(["id": id, "error": why]) } }

  private func receive(_ data: Data) {
    guard let m = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      return complain("Each line must be one JSON object, like {\"id\":1,\"agent\":\"Codex\",\"method\":\"get_state\",\"params\":{}}.")
    }
    let id = m["id"] ?? NSNull()
    guard let method = m["method"] as? String, !method.isEmpty else { return complain("The request needs a \"method\", for example get_state.", id: id) }
    guard m["params"] == nil || m["params"] is NSNull || m["params"] is [String: Any] else { return complain("\"params\" must be a JSON object.", id: id) }
    let params = m["params"] as? [String: Any] ?? [:], agent = Wire.agentName(m["agent"] as? String)

    let key = UUID()
    lock.lock()
    guard !gone, tasks.count < Self.maxRunning else {
      lock.unlock()
      return complain("Too many requests are running on this connection. Wait for some to finish.", id: id)
    }
    tasks[key] = Task { [self] in
      var reply: [String: Any] = ["id": id]
      do {
        reply["result"] = method == "wait_for_event" ? try await waitForEvent(params, agent) : try await host.handle(method: method, params: params, agent: agent)
      } catch { reply["error"] = Wire.sentence(error) }
      let done = reply
      writes.async { [self] in
        send(done)
        lock.lock(); tasks[key] = nil; lock.unlock()
      }
    }
    lock.unlock()
  }

  /// Call on `writes`.
  private func send(_ reply: [String: Any]) {
    var d = Wire.line(reply) ?? Wire.line(["id": reply["id"] ?? NSNull(), "error": "And Then produced an answer that could not be sent. This is a bug in the app."])!
    if d.count > Wire.maxMessage { d = Wire.line(["id": reply["id"] ?? NSNull(), "error": "The answer is larger than \(Wire.maxMessage >> 20) MB. Ask for less, for example one chapter."])! }
    if !Wire.writeAll(fd, d) { Wire.hangUp(fd) }
  }

  private func waitForEvent(_ p: [String: Any], _ agent: String) async throws -> [String: Any] {
    let all = AgentEvent.Name.allCases.map(\.rawValue)
    var names: [String] = []
    if let given = p["names"], !(given is NSNull) {
      guard let list = given as? [String] else { throw ATError("\"names\" must be a list of event names. The events are \(all.joined(separator: ", ")).") }
      names = list
    }
    if let odd = names.first(where: { !all.contains($0) }) { throw ATError("There is no event called \(odd). The events are \(all.joined(separator: ", ")).") }
    let seconds = (p["timeout_seconds"] as? NSNumber)?.doubleValue ?? 45
    let timeout = seconds.isFinite ? min(max(seconds, 0), 300) : 45
    let hears = names.isEmpty || names.contains(AgentEvent.Name.writerAsked.rawValue)
    if hears { bus.listeners.arrive(agent) }
    defer { if hears { bus.listeners.leave(agent, gone: Task.isCancelled) } }
    guard let r = await bus.wait(names: Set(names), after: (p["cursor"] as? NSNumber)?.intValue, timeout: timeout) else { throw CancellationError() }
    return r
  }
}
