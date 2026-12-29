import Foundation
import ATCore
#if os(Windows)
import CWin
#endif

/// Talks to the running app. Each call opens its own connection, so calls never wait for each other
/// and cancelling the task cancels the work in the app.
public final class BridgeClient: @unchecked Sendable {
  public static let notRunning = ATError("And Then is not running. Open the And Then app, then try again.")
  public let socket: URL
  public init(socket: URL = ATPaths.socket) { self.socket = socket }

  /// True when an app is listening.
  public var isRunning: Bool {
    guard let c = try? Wire.connect(socket), c.fd >= 0 else { return false }
    Wire.close(c.fd)
    return true
  }

  /// Throws `notRunning`, or an ATError carrying the app's own sentence.
  public func call(_ method: String, _ params: [String: Any] = [:], agent: String) async throws -> [String: Any] {
    guard let line = Wire.line(["id": 1, "agent": agent, "method": method, "params": params]) else { throw ATError("Those parameters cannot be written as JSON.") }
    guard line.count <= Wire.maxMessage else { throw ATError("That request is larger than \(Wire.maxMessage >> 20) MB. Send less at once, or pass a file path.") }
    var c = try Wire.connect(socket)
    // A full queue refuses just like a dead socket does, so ask again before giving up.
    for _ in 0..<5 where Wire.refused(c.error) { try await Task.sleep(nanoseconds: 30_000_000); c = try Wire.connect(socket) }
    guard c.fd >= 0 else {
      if Wire.absent(c.error) { throw Self.notRunning }
      throw ATError("Could not reach And Then at \(socket.path): \(Wire.why(c.error)). If you run in a sandbox, allow access to that socket.")
    }
    let wire = Line(fd: c.fd)
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (k: CheckedContinuation<[String: Any], Error>) in
        Thread.detachNewThread { k.resume(with: Result { try wire.exchange(line) }) }
      }
    } onCancel: { wire.hangUp() }
  }

  /// Owns the descriptor, so a late cancel can never touch a reused number.
  private final class Line: @unchecked Sendable {
    let fd: Int32
    private let lock = NSLock()
    private var cancelled = false
    init(fd: Int32) { self.fd = fd; Wire.timeouts(fd, read: 600, write: 30) }
    deinit { Wire.close(fd) }
    func hangUp() { lock.lock(); cancelled = true; lock.unlock(); Wire.hangUp(fd) }
    func exchange(_ request: Data) throws -> [String: Any] {
      let sent = Wire.writeAll(fd, request)
      var reader = LineReader(fd: fd, limit: Wire.maxMessage + 1024)
      let item = reader.next()
      lock.lock(); let stopped = cancelled; lock.unlock()
      if stopped { throw CancellationError() }
      guard case .line(let d) = item, let m = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
        throw ATError(Wire.waitedTooLong(reader.failure) ? "And Then did not answer within ten minutes. Try again."
          : sent ? "And Then closed before it answered. Check that the app is open, then try again." : "And Then stopped listening. Try again.")
      }
      if let e = m["error"] as? String { throw ATError(e) }
      return m["result"] as? [String: Any] ?? [:]
    }
  }

  /// Like `call`, but opens the app first when it is not running.
  public func callOpeningApp(_ method: String, _ params: [String: Any] = [:], agent: String) async throws -> [String: Any] {
    do { return try await call(method, params, agent: agent) } catch let e as ATError where e == Self.notRunning {
      try await Launcher.shared.open(for: self)
      return try await call(method, params, agent: agent)
    }
  }
}

/// Opens the app once, however many calls are waiting for it.
actor Launcher {
  static let shared = Launcher()
  private var opening: Task<Void, Error>?

  func open(for client: BridgeClient) async throws {
    if let opening { return try await opening.value }
    let t = Task { try await Self.launch(client) }
    opening = t
    defer { opening = nil }
    try await t.value
  }

  #if os(Windows)
  private static func launch(_ client: BridgeClient) async throws {
    let env = ProcessInfo.processInfo.environment
    let here = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("AndThen.exe")
    let installed = Win.get("LOCALAPPDATA", in: env).map { URL(fileURLWithPath: $0).appendingPathComponent("Programs/And Then/AndThen.exe") }
    var app = [here, installed].compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }
    if let named = Win.get("ANDTHEN_APP", in: env), !named.isEmpty {
      app = URL(fileURLWithPath: named)
      guard FileManager.default.fileExists(atPath: named) else {
        throw ATError("And Then is not running, and there is no app at \(named) (from ANDTHEN_APP). Open And Then yourself, or correct ANDTHEN_APP.")
      }
    }
    // ANDTHEN_HOME reaches the app by itself: a program started here has the same environment.
    guard let app, Win.wide(Win.path(app), { exe in Win.wide("--background") { cw_open_app(exe, $0) } }) == 1 else {
      throw ATError("And Then is not running and could not be opened from here. Ask the writer to open the And Then app, then try again.")
    }
    for _ in 0..<75 { if client.isRunning { return }; try await Task.sleep(nanoseconds: 200_000_000) }
    throw ATError("And Then is not running and could not be opened from here. Ask the writer to open the And Then app, then try again.")
  }
  #else
  private static func launch(_ client: BridgeClient) async throws {
    let env = ProcessInfo.processInfo.environment
    let home = env["ANDTHEN_HOME"].flatMap { $0.isEmpty ? nil : $0 }
    let named = env["ANDTHEN_APP"].flatMap { $0.isEmpty ? nil : $0 }
    let p = Process()
    // Without -g the app would come forward and take the keyboard from whatever the person is doing.
    var args = ["-g"]
    if let home { args += ["-n", "--env", "ANDTHEN_HOME=\(home)"] }
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    if let named {
      var isFolder: ObjCBool = false
      guard FileManager.default.fileExists(atPath: named, isDirectory: &isFolder) else {
        throw ATError("And Then is not running, and there is no app at \(named) (from ANDTHEN_APP). Open And Then yourself, or correct ANDTHEN_APP.")
      }
      if isFolder.boolValue { args.append(named) } else { p.executableURL = URL(fileURLWithPath: named); args = [] }
    } else if let own = enclosingApp() { args.append(own) } else { args += ["-b", "com.andthen.app"] }
    p.arguments = args
    p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { throw ATError("And Then is not running and could not be opened (\(error.localizedDescription)). Ask the writer to open it.") }
    for _ in 0..<75 {
      if client.isRunning { return }
      if p.executableURL?.path == "/usr/bin/open", !p.isRunning, p.terminationStatus != 0 { break }
      try await Task.sleep(nanoseconds: 200_000_000)
    }
    if client.isRunning { return }
    throw ATError("And Then is not running and could not be opened from here. Ask the writer to open the And Then app, then try again.")
  }

  /// The app this executable is packed in, when it is.
  private static func enclosingApp() -> String? {
    guard let exe = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
    let contents = exe.deletingLastPathComponent().deletingLastPathComponent(), app = contents.deletingLastPathComponent()
    return contents.lastPathComponent == "Contents" && app.pathExtension == "app" ? app.path : nil
  }
  #endif
}
