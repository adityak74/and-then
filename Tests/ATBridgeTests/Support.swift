import Foundation
import Testing
import ATCore
@testable import ATBridge

final class FakeHost: AgentHost, @unchecked Sendable {
  private let lock = NSLock()
  private var _calls: [(method: String, agent: String, params: [String: Any])] = [], _cancelled = 0
  var calls: [(method: String, agent: String, params: [String: Any])] { lock.withLock { _calls } }
  var cancelled: Int { lock.withLock { _cancelled } }
  var png = ""

  func handle(method: String, params: [String: Any], agent: String) async throws -> [String: Any] {
    lock.withLock { _calls.append((method, agent, params)) }
    switch method {
    case "get_state": return ["open": ["id": "p1", "title": "Mara"], "controls": [Any]()]
    case "read_draft": return ["text": "She said \"no\".\nThe kettle clicked."]
    case "leave_note", "reply_to_note": return ["note_id": "n1"]
    case "look_at_app": return ["png_path": png]
    case "echo": return params
    case "big": return ["text": String(repeating: "x", count: Wire.maxMessage)]
    case "unsendable": return ["when": Date()]
    case "slow", "draw_panel":
      do { try await Task.sleep(nanoseconds: UInt64((params["seconds"] as? Double ?? 30) * 1e9)) } catch { lock.withLock { _cancelled += 1 }; throw error }
      return ["panel_id": "s"]
    default: throw ATError("And Then cannot do \(method).")
    }
  }
}

/// A temporary ANDTHEN_HOME with a server in it.
final class Home {
  let url: URL, host = FakeHost(), server: BridgeServer
  var socket: URL { url.appendingPathComponent("agent.sock") }
  var client: BridgeClient { BridgeClient(socket: socket) }
  init(start: Bool = true) throws {
    url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("atb-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    setenv("ANDTHEN_HOME", url.path, 1)   // nothing here may fall back to the real library
    server = BridgeServer(socket: url.appendingPathComponent("agent.sock"), host: host)
    if start { try server.start() }
  }
  deinit { server.stop(); try? FileManager.default.removeItem(at: url) }
}

/// Speaks raw bytes to the socket.
final class Raw {
  let fd: Int32
  private var reader: LineReader
  init(_ url: URL) throws {
    let c = try Wire.connect(url)
    guard c.fd >= 0 else { throw ATError("connect: \(c.error)") }
    fd = c.fd
    Wire.setTimeout(fd, SO_RCVTIMEO, seconds: 8)
    reader = LineReader(fd: fd, limit: Wire.maxMessage * 2)
  }
  deinit { close(fd) }
  func send(_ s: String) { _ = Wire.writeAll(fd, Data((s + "\n").utf8)) }
  func read() -> [String: Any]? {
    guard case .line(let d) = reader.next() else { return nil }
    return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
  }
}

func eventually(_ seconds: Double = 5, _ test: () -> Bool) async -> Bool {
  let end = Date().addingTimeInterval(seconds)
  while Date() < end { if test() { return true }; try? await Task.sleep(nanoseconds: 20_000_000) }
  return test()
}

/// The built andthen-mcp, next to the test bundle.
let binary: URL = {
  var info = Dl_info()
  dladdr(#dsohandle, &info)
  var u = URL(fileURLWithPath: String(cString: info.dli_fname))
  while u.path != "/", !FileManager.default.isExecutableFile(atPath: u.appendingPathComponent("andthen-mcp").path) { u.deleteLastPathComponent() }
  return u.appendingPathComponent("andthen-mcp")
}()

/// The real executable with pipes.
final class Tool {
  let process = Process(), stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
  private var reader: LineReader
  init(_ home: URL, _ args: [String] = [], env: [String: String] = [:]) throws {
    process.executableURL = binary
    process.arguments = args
    process.environment = ["ANDTHEN_HOME": home.path, "ANDTHEN_APP": "/nonexistent/And Then.app", "PATH": "/usr/bin:/bin"].merging(env) { $1 }
    process.standardInput = stdin; process.standardOutput = stdout; process.standardError = stderr
    try process.run()
    let p = process
    _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)   // a tool that has gone fails its test, not the whole run
    DispatchQueue.global().asyncAfter(deadline: .now() + 25) { if p.isRunning { p.terminate() } }   // a hang fails instead of blocking the run
    reader = LineReader(fd: stdout.fileHandleForReading.fileDescriptor)
  }
  func send(_ o: [String: Any]) { _ = Wire.writeAll(stdin.fileHandleForWriting.fileDescriptor, Wire.line(o)!) }
  func raw(_ s: String) { _ = Wire.writeAll(stdin.fileHandleForWriting.fileDescriptor, Data((s + "\n").utf8)) }
  func read() -> [String: Any]? {
    guard case .line(let d) = reader.next() else { return nil }
    return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
  }
  func ask(_ id: Int, _ method: String, _ params: [String: Any] = [:]) -> [String: Any] {
    send(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
    let r = read() ?? [:]
    #expect(r["id"] as? Int == id && r["jsonrpc"] as? String == "2.0")
    return r
  }
  func finish() -> (code: Int32, out: String, err: String) {
    try? stdin.fileHandleForWriting.close()
    let o = stdout.fileHandleForReading.readDataToEndOfFile(), e = stderr.fileHandleForReading.readDataToEndOfFile()
    // Not waitUntilExit(): on Swift's shared threads it can miss the exit and wait for ever.
    let limit = Date().addingTimeInterval(20)
    while process.isRunning, Date() < limit { usleep(5_000) }
    guard !process.isRunning else { process.terminate(); return (-1, String(decoding: o, as: UTF8.self), "did not exit") }
    return (process.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
  }
}
