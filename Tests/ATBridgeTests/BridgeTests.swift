import Foundation
import Testing
import ATCore
#if os(Windows)
import CWin
#endif
@testable import ATBridge

@Suite(.serialized) struct BridgeTests {
  @Test func answersAndNamesTheAgent() async throws {
    let h = try Home()
    let r = try await h.client.call("get_state", agent: "Codex")
    #expect((r["open"] as? [String: Any])?["id"] as? String == "p1")
    #expect(h.host.calls.last?.agent == "Codex")
    _ = try await h.client.call("get_state", agent: " You ")   // "you" signs the writer's own notes
    #expect(h.host.calls.last?.agent == "An agent")
    await #expect(throws: ATError("And Then cannot do nonsense.")) { try await h.client.call("nonsense", agent: "x") }
    await #expect(throws: ATError.self) { try await h.client.call("unsendable", agent: "x") }
    await #expect(throws: ATError.self) { try await h.client.call("big", agent: "x") }
  }

  @Test func socketIsPrivateAndCleanedUp() async throws {
    let h = try Home()
    #if os(Windows)
    #expect(Win.kind(h.socket) != .missing)      // its folder is what keeps other people out here
    #else
    var i = stat()
    #expect(stat(h.socket.path, &i) == 0 && i.st_mode & 0o777 == 0o600 && i.st_mode & S_IFMT == S_IFSOCK)
    #endif
    h.server.stop(); h.server.stop()
    #if os(Windows)
    #expect(Win.kind(h.socket) == .missing)
    #else
    #expect(lstat(h.socket.path, &i) != 0)
    #endif
    await #expect(throws: BridgeClient.notRunning) { try await h.client.call("get_state", agent: "x") }
    try h.server.start()
    #expect(h.client.isRunning)
  }

  @Test func replacesAStaleSocketButNeverALiveOne() async throws {
    let h = try Home(start: false)
    #if os(Windows)
    let old = cw_listen_local(try Wire.path(h.socket), 4)
    #expect(old >= 0)
    #expect(throws: ATError.self) { try h.server.start() }
    #else
    var a = try Wire.address(h.socket)
    let old = socket(AF_UNIX, SOCK_STREAM, 0)
    _ = fcntl(old, F_SETFD, FD_CLOEXEC)       // or a command started by another test keeps it open
    #expect(withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(old, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } } == 0)
    // Someone listens there without holding our lock: still not ours to take.
    listen(old, 4)
    #expect(throws: ATError.self) { try h.server.start() }
    #endif
    Wire.close(old)
    await #expect(throws: BridgeClient.notRunning) { try await h.client.call("get_state", agent: "x") }
    try h.server.start()
    let second = BridgeServer(socket: h.socket, host: FakeHost())
    #expect(throws: ATError.self) { try second.start() }
    second.stop()
    _ = try await h.client.call("get_state", agent: "x")
    // A plain file in the way is left alone.
    let f = try Home(start: false)
    try Data("mine".utf8).write(to: f.socket)
    #expect(throws: ATError.self) { try f.server.start() }
    #expect(try Data(contentsOf: f.socket) == Data("mine".utf8))
  }

  @Test func manyClientsAtOnce() async throws {
    let h = try Home()
    try await withThrowingTaskGroup(of: Bool.self) { g in
      for n in 0..<50 { g.addTask { try await h.client.call("echo", ["n": n, "t": "line\nbreak é"], agent: "a")["n"] as? Int == n } }
      for try await ok in g { #expect(ok) }
    }
  }

  @Test func oneConnectionRunsRequestsSideBySide() async throws {
    let h = try Home(), c = try Raw(h.socket)
    c.send(#"{"id":"slow","method":"slow","params":{"seconds":0.5}}"#)
    c.send(#"{"id":2,"method":"echo","params":{"a":1}}"#)
    #expect(c.read()?["id"] as? Int == 2)
    let r = c.read()
    #expect(r?["id"] as? String == "slow" && (r?["result"] as? [String: Any])?["panel_id"] as? String == "s")
    for n in 0..<40 { c.send(#"{"id":\#(n),"method":"slow","params":{"seconds":0.2}}"#) }
    let all = (0..<40).compactMap { _ in c.read() }
    #expect(all.count == 40 && all.filter { $0["error"] != nil }.count == 8)
  }

  @Test func survivesBadInput() async throws {
    let h = try Home(), c = try Raw(h.socket)
    for bad in ["not json", "[1,2]", "{}", #"{"id":1,"method":5}"#, #"{"id":1,"method":"echo","params":[1]}"#, "\u{0}\u{1}", String(repeating: "[", count: 5000)] {
      c.send(bad)
      #expect(c.read()?["error"] is String, "\(bad.prefix(20))")
    }
    _ = Wire.writeAll(c.fd, Data([0xff, 0xfe, 0x80, 10]))
    #expect(c.read()?["error"] is String)
    c.send("   ")
    // Too large: told once, the rest is skipped, and the connection still works.
    c.send(String(repeating: "x", count: Wire.maxMessage + 200_000))
    #expect((c.read()?["error"] as? String)?.contains("larger than") == true)
    c.send(#"{"id":7,"method":"echo","params":{"ok":true}}"#)
    #expect(c.read()?["id"] as? Int == 7)
    await #expect(throws: ATError.self) { try await h.client.call("echo", ["t": String(repeating: "x", count: Wire.maxMessage)], agent: "a") }
  }

  @Test func leavingCancelsTheWork() async throws {
    let h = try Home()
    do { let c = try Raw(h.socket); c.send(#"{"id":1,"method":"slow"}"#); #expect(await eventually { h.host.calls.count == 1 }) }
    #expect(await eventually { h.host.cancelled == 1 })
    // Replies to someone who has just left must not raise SIGPIPE.
    for _ in 0..<20 { let c = try Raw(h.socket); c.send(#"{"id":1,"method":"slow","params":{"seconds":0.01}}"#) }
    let t = Task { try await h.client.call("slow", agent: "a") }
    // The twenty may still be arriving, in any order; this one and the very first are the ones without parameters.
    #expect(await eventually { h.host.calls.filter { $0.params.isEmpty }.count == 2 })
    t.cancel()
    await #expect(throws: CancellationError.self) { try await t.value }
    _ = try await h.client.call("get_state", agent: "a")
    // Stopping the server answers nobody and hangs nobody.
    let u = Task { try await h.client.call("slow", agent: "a") }
    try await Task.sleep(nanoseconds: 200_000_000)
    h.server.stop()
    await #expect(throws: ATError.self) { try await u.value }
  }

  #if !os(Windows)      // Windows cannot tell a client that has only finished sending from one that has left, and has no `nc -U` that would do so
  @Test func answersAfterHalfClose() async throws {   // echo '{...}' | nc -U agent.sock
    let h = try Home(), c = try Raw(h.socket)
    c.send(#"{"id":1,"method":"slow","params":{"seconds":0.4}}"#)
    shutdown(c.fd, SHUT_WR)
    #expect(c.read()?["result"] != nil)
    #expect(c.read() == nil)
  }
  #endif

  @Test func turnsAwayTooManyClients() async throws {
    let h = try Home()
    let crowd = try (0..<BridgeServer.maxClients).map { _ in try Raw(h.socket) }
    for c in crowd { c.send(#"{"id":1,"method":"echo"}"#); #expect(c.read() != nil) }
    #expect((try Raw(h.socket).read()?["error"] as? String)?.contains("Too many agents") == true)
    _ = crowd.count
  }

  @Test func waitsForEvents() async throws {
    let h = try Home(), client = h.client
    let before = Date()
    let none = try await client.call("wait_for_event", ["timeout_seconds": 0.3], agent: "a")
    #expect(none["event"] == nil && Date().timeIntervalSince(before) >= 0.3)
    let start = try #require(none["cursor"] as? Int)

    async let drawn = client.call("wait_for_event", ["names": ["panel.drawn"], "timeout_seconds": 8], agent: "a")
    async let any = client.call("wait_for_event", ["timeout_seconds": 8], agent: "b")
    try await Task.sleep(nanoseconds: 300_000_000)
    h.server.emit(AgentEvent(.textSettled, ["words": "12"]))
    h.server.emit(AgentEvent(.panelDrawn, ["beat": "3"]))
    let d = try await drawn, a = try await any
    #expect(d["event"] as? String == "panel.drawn" && d["payload"] as? [String: String] == ["beat": "3"])
    #expect(a["event"] as? String == "text.settled")

    // The cursor gives back what was missed, once each, in order.
    var cursor = start, seen: [String] = []
    while true {
      let r = try await client.call("wait_for_event", ["cursor": cursor, "timeout_seconds": 0], agent: "a")
      cursor = r["cursor"] as! Int
      guard let e = r["event"] as? String else { break }
      seen.append(e)
    }
    #expect(seen == ["text.settled", "panel.drawn"])
    await #expect(throws: ATError.self) { try await client.call("wait_for_event", ["names": ["panel.eaten"]], agent: "a") }
    #expect(h.host.calls.isEmpty)
  }
}

#if os(Windows)
@Suite(.serialized) struct HookTests {
  func hook(_ h: Home, _ name: String, _ lines: String) throws {
    let u = h.url.appendingPathComponent("hooks/\(name)")
    try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(("@echo off\r\n" + lines.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n").utf8).write(to: u)
  }

  @Test func runsTheHookNamedAfterTheEvent() async throws {
    let h = try Home(start: false), out = h.url.appendingPathComponent("out"), p = Win.path(out)
    try hook(h, "panel.drawn.cmd", "\"%SystemRoot%\\System32\\more.com\" > \"\(p).part\"\necho %ANDTHEN_EVENT%>\"\(p).name\"\nmove \"\(p).part\" \"\(p)\" >nul")
    let r = HookRunner(folder: h.url.appendingPathComponent("hooks")), start = Date()
    r.fire(AgentEvent(.panelDrawn, ["beat": "3", "note": String(repeating: "x", count: 1000)]))
    r.fire(AgentEvent(.noteAdded))   // no such hook: nothing happens
    #expect(Date().timeIntervalSince(start) < 3)
    #expect(await eventually(10) { FileManager.default.fileExists(atPath: out.path) })
    let said = try String(contentsOf: out, encoding: .utf8)
    #expect(said.contains(#""event":"panel.drawn""#) && said.contains(#""beat":"3""#))
    #expect(try String(contentsOfFile: out.path + ".name", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) == "panel.drawn")
  }
  @Test func refusesUnsafeFiles() async throws {
    let h = try Home(start: false), bad = h.url.appendingPathComponent("bad"), good = h.url.appendingPathComponent("good"), folder = h.url.appendingPathComponent("hooks")
    try hook(h, "note.added", "echo x>\"\(Win.path(bad))\"")                 // no ending Windows would run
    try hook(h, "text.settled.ps1", "echo x>\"\(Win.path(bad))\"")
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("reel.ready.exe"), withIntermediateDirectories: true)
    try hook(h, "lens.opened.cmd", "echo x>\"\(Win.path(good))\"")
    let r = HookRunner(folder: folder)
    for e in [AgentEvent.Name.noteAdded, .textSettled, .reelReady, .lensOpened] { r.fire(AgentEvent(e)) }
    #expect(await eventually(10) { FileManager.default.fileExists(atPath: good.path) })
    try await Task.sleep(nanoseconds: 300_000_000)
    #expect(!FileManager.default.fileExists(atPath: bad.path))
  }
  @Test func stopsAHookThatHangsAndItsChildren() async throws {
    let h = try Home(start: false), late = h.url.appendingPathComponent("late"), began = h.url.appendingPathComponent("began")
    try hook(h, "panel.drawn.cmd", "echo x>\"\(Win.path(began))\"\nstart /b cmd /c \"ping -n 6 127.0.0.1 >nul & echo x>\"\(Win.path(late))\"\"\nping -n 60 127.0.0.1 >nul")
    HookRunner(folder: h.url.appendingPathComponent("hooks"), timeout: 2).fire(AgentEvent(.panelDrawn))
    #expect(await eventually(10) { FileManager.default.fileExists(atPath: began.path) })
    try await Task.sleep(nanoseconds: 8_000_000_000)
    #expect(!FileManager.default.fileExists(atPath: late.path))        // its child went with it
  }
}
#else
@Suite(.serialized) struct HookTests {
  func hook(_ h: Home, _ name: String, _ script: String, mode: Int = 0o755) throws -> URL {
    let u = h.url.appendingPathComponent("hooks/\(name)")
    try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(script.utf8).write(to: u)
    try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: u.path)
    return u
  }

  @Test func runsTheHookNamedAfterTheEvent() async throws {
    let h = try Home(start: false), out = h.url.appendingPathComponent("out")
    _ = try hook(h, "panel.drawn", "#!/bin/sh\ncat > \"\(out.path).part\"\necho $ANDTHEN_EVENT >> \"\(out.path).part\"\nmv \"\(out.path).part\" \"\(out.path)\"\n")
    let r = HookRunner(folder: h.url.appendingPathComponent("hooks"))
    let start = Date()
    r.fire(AgentEvent(.panelDrawn, ["beat": "3", "note": String(repeating: "é", count: 100_000)]))
    r.fire(AgentEvent(.noteAdded))   // no such hook: nothing happens
    let took = Date().timeIntervalSince(start); print("SPEED firing hooks \(took) s")
    #expect(took < (ProcessInfo.processInfo.environment["ANDTHEN_SPEED"] == "1" ? 0.1 : 3))
    #expect(await eventually { FileManager.default.fileExists(atPath: out.path) })
    let lines = try String(contentsOf: out, encoding: .utf8).split(separator: "\n")
    let o = try JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any]
    #expect(o?["event"] as? String == "panel.drawn" && (o?["payload"] as? [String: String])?["beat"] == "3")
    #expect(lines[1] == "panel.drawn")
  }

  @Test func refusesUnsafeFiles() async throws {
    let h = try Home(start: false), folder = h.url.appendingPathComponent("hooks")
    let bad = h.url.appendingPathComponent("bad"), good = h.url.appendingPathComponent("good")
    let touch = "#!/bin/sh\ntouch \"\(bad.path)\"\n"
    _ = try hook(h, "panel.drawn", touch, mode: 0o644)
    _ = try hook(h, "note.added", touch, mode: 0o777)
    let real = try hook(h, "elsewhere", touch)
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("text.settled"), withDestinationURL: real)
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("reel.ready"), withIntermediateDirectories: true)
    _ = try hook(h, "lens.opened", "#!/bin/sh\ntouch \"\(good.path)\"\n")
    let r = HookRunner(folder: folder)
    for e in [AgentEvent.Name.panelDrawn, .noteAdded, .textSettled, .reelReady, .lensOpened] { r.fire(AgentEvent(e)) }
    #expect(await eventually { FileManager.default.fileExists(atPath: good.path) })
    try await Task.sleep(nanoseconds: 300_000_000)
    #expect(!FileManager.default.fileExists(atPath: bad.path))
  }

  @Test func stopsAHookThatHangsAndItsChildren() async throws {
    let h = try Home(start: false), pid = h.url.appendingPathComponent("pid")
    _ = try hook(h, "panel.drawn", "#!/bin/sh\ntrap '' TERM\nsleep 60 &\necho $! > \"\(pid.path)\"\nwait\nwait\n")
    HookRunner(folder: h.url.appendingPathComponent("hooks"), timeout: 3).fire(AgentEvent(.panelDrawn))
    #expect(await eventually { (try? String(contentsOf: pid, encoding: .utf8))?.isEmpty == false })
    let child = try #require(pid_t(String(contentsOf: pid, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
    #expect(await eventually(12) { kill(child, 0) != 0 })
  }
}
#endif
