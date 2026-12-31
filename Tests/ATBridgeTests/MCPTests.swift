import Foundation
#if os(macOS)
import ImageIO
#endif
import Testing
import ATCore
@testable import ATBridge

@Suite(.serialized) struct MCPTests {
  let meta: [String: Any] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": [String: Any](),
                             "io.modelcontextprotocol/clientInfo": ["name": "codex-mcp-client", "version": "1"]]
  func result(_ r: [String: Any]) -> [String: Any] { r["result"] as? [String: Any] ?? [:] }
  func code(_ r: [String: Any]) -> Int? { (r["error"] as? [String: Any])?["code"] as? Int }
  func content(_ r: [String: Any]) -> [[String: Any]] { result(r)["content"] as? [[String: Any]] ?? [] }
  func text(_ r: [String: Any]) -> String { content(r).first?["text"] as? String ?? "" }

  @Test func wholeConversationWithHandshake() throws {
    let h = try Home(), t = try Tool(h.url)
    let png = h.url.appendingPathComponent("w.png")
    try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")).write(to: png)
    h.host.png = png.path

    let i = result(t.ask(1, "initialize", ["protocolVersion": "2025-06-18", "capabilities": [String: Any](), "clientInfo": ["name": "claude-code", "version": "2"]]))
    #expect(i["protocolVersion"] as? String == "2025-06-18")
    #expect((i["instructions"] as? String)?.contains(AgentTools.rule) == true)
    #expect((i["serverInfo"] as? [String: Any])?["name"] as? String == "and-then")
    t.send(["jsonrpc": "2.0", "method": "notifications/initialized"])
    #expect(result(t.ask(2, "ping")).isEmpty)

    let tools = result(t.ask(3, "tools/list"))["tools"] as? [[String: Any]] ?? []
    #expect(tools.count == 23)
    let reading = tools.filter { ($0["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool == true }.compactMap { $0["name"] as? String }
    #expect(Set(reading) == ["get_state", "list_projects", "read_draft", "list_notes", "list_panels", "get_story", "look_at_app", "wait_for_event", "look_up_word", "list_voice_notes"])

    #expect(text(t.ask(4, "tools/call", ["name": "get_state"])).contains("Mara"))
    #expect(h.host.calls.last?.agent == "Claude Code")
    #expect(text(t.ask(5, "tools/call", ["name": "read_draft", "arguments": ["beat": "0"]])) == "She said \"no\".\nThe kettle clicked.")
    #expect(h.host.calls.last?.params["beat"] as? Int == 0)
    #expect(text(t.ask(6, "tools/call", ["name": "leave_note", "arguments": ["quote": "no", "text": "Why?"]])) == #"{"note_id":"n1"}"#)

    let look = content(t.ask(7, "tools/call", ["name": "look_at_app"]))
    #expect(look.count == 2 && look[1]["type"] as? String == "image" && look[1]["mimeType"] as? String == "image/png")
    #expect(Data(base64Encoded: look[1]["data"] as? String ?? "") == (try Data(contentsOf: png)))
    #expect((look[0]["text"] as? String)?.contains(png.path) == true)

    let wrong = t.ask(8, "tools/call", ["name": "leave_note", "arguments": ["quote": "no"]])
    #expect(result(wrong)["isError"] as? Bool == true && text(wrong).contains("needs \"text\""))
    #expect(text(t.ask(9, "tools/call", ["name": "list_panels"])) == "And Then cannot do list_panels.")
    #expect(code(t.ask(10, "tools/call", ["name": "edit_draft"])) == -32602)
    #expect(code(t.ask(11, "prompts/list")) == -32601)
    #expect((result(t.ask(12, "resources/list"))["resources"] as? [Any])?.count == 2)
    #expect(((result(t.ask(13, "resources/read", ["uri": "andthen://draft"]))["contents"] as? [[String: Any]])?.first?["text"] as? String)?.hasPrefix("She said") == true)
    #expect(code(t.ask(14, "resources/read", ["uri": "file:///etc/passwd"])) == -32002)
    t.raw("{oops"); #expect(code(t.read() ?? [:]) == -32700)
    t.raw("[1]"); #expect(code(t.read() ?? [:]) == -32600)
    t.raw(String(repeating: "x", count: Wire.maxMessage + 10)); #expect(code(t.read() ?? [:]) == -32600)
    #expect(result(t.ask(15, "ping")).isEmpty)
    let end = t.finish()
    #expect(end.code == 0 && end.out.isEmpty && end.err.isEmpty)
  }

  @Test func statelessProtocol() throws {
    let h = try Home(), t = try Tool(h.url)
    let d = result(t.ask(1, "server/discover", ["_meta": meta]))
    #expect(d["supportedVersions"] as? [String] == ["2026-07-28"] && d["resultType"] as? String == "complete" && d["ttlMs"] is Int && d["cacheScope"] as? String == "public")
    let r = t.ask(2, "tools/call", ["name": "get_state", "_meta": meta])
    #expect(result(r)["resultType"] as? String == "complete" && (result(r)["_meta"] as? [String: Any])?["io.modelcontextprotocol/serverInfo"] != nil)
    #expect(h.host.calls.last?.agent == "Codex")
    var old = meta; old["io.modelcontextprotocol/protocolVersion"] = "1900-01-01"
    let e = t.ask(3, "tools/list", ["_meta": old])
    #expect(code(e) == -32022 && ((e["error"] as? [String: Any])?["data"] as? [String: Any])?["supported"] as? [String] == ["2026-07-28"])
    #expect(code(t.ask(4, "tools/list", ["_meta": ["io.modelcontextprotocol/protocolVersion": "2026-07-28"]])) == -32602)
    #expect(code(t.ask(5, "server/discover")) == -32602)
    #expect(result(t.ask(6, "initialize", ["protocolVersion": "2099-01-01"]))["protocolVersion"] as? String == "2025-11-25")
    _ = t.finish()
  }

  @Test func callsOverlapAndCanBeCancelled() async throws {
    let h = try Home(), t = try Tool(h.url)
    t.send(["jsonrpc": "2.0", "id": "a", "method": "tools/call", "params": ["name": "draw_panel", "arguments": ["beat": 1]]])
    t.send(["jsonrpc": "2.0", "id": "w", "method": "tools/call", "params": ["name": "wait_for_event", "arguments": ["names": ["panel.drawn"], "timeout_seconds": 10]]])
    #expect(text(t.ask(1, "tools/call", ["name": "get_state"])).contains("Mara"))
    #expect(await eventually { h.host.calls.contains { $0.method == "draw_panel" } })
    t.send(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": "a"]])
    #expect(await eventually { h.host.cancelled == 1 })
    try await Task.sleep(nanoseconds: 200_000_000)
    h.server.emit(AgentEvent(.panelDrawn, ["beat": "1"]))
    let w = t.read() ?? [:]
    #expect(w["id"] as? String == "w" && text(w).contains("panel.drawn"))
    #expect(t.finish().out.isEmpty)   // nothing was said about the cancelled call
  }

  @Test func piped() throws {   // answers still arrive when stdin closes at once
    let h = try Home(), t = try Tool(h.url)
    t.send(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "get_state"]])
    #expect(t.finish().out.contains("Mara"))
  }

  @Test func saysWhatToDoWhenTheAppIsClosed() throws {
    let h = try Home(start: false), t = try Tool(h.url)
    #expect((result(t.ask(1, "tools/list"))["tools"] as? [Any])?.count == 23)
    let r = t.ask(2, "tools/call", ["name": "get_state"])
    #expect(result(r)["isError"] as? Bool == true && text(r).contains("Open And Then"))
    _ = t.finish()
  }

  @Test func opensTheAppOnceForManyCalls() async throws {
    let h = try Home(start: false), log = h.url.appendingPathComponent("opened"), app = h.url.appendingPathComponent("app.cmd")
    #if os(Windows)
    try Data("@echo x>>\"\(Win.path(log))\"\r\n".utf8).write(to: app)
    #else
    try Data("#!/bin/sh\necho x >> \"\(log.path)\"\n".utf8).write(to: app)
    chmod(app.path, 0o755)
    #endif
    let t = try Tool(h.url, env: ["ANDTHEN_APP": app.path])
    for i in 1...3 { t.send(["jsonrpc": "2.0", "id": i, "method": "tools/call", "params": ["name": "get_state"]]) }
    #expect(await eventually { FileManager.default.fileExists(atPath: log.path) })
    try await Task.sleep(nanoseconds: 300_000_000)
    try h.server.start()
    for _ in 1...3 { #expect(text(t.read() ?? [:]).contains("Mara")) }
    #expect(try String(contentsOf: log, encoding: .utf8).filter { $0 != "\r" && $0 != "\r\n" && $0 != "\n" } == "x")
    _ = t.finish()
  }

  @Test func commandLine() async throws {
    let h = try Home()
    var r = try Tool(h.url, ["call", "leave_note", #"{"quote":"no","text":"Why?"}"#], env: ["ANDTHEN_AGENT": "Script"]).finish()
    #expect(r.code == 0 && r.out == "{\"note_id\":\"n1\"}\n" && h.host.calls.last?.agent == "Script")
    let piped = try Tool(h.url, ["call", "read_draft", "-"]); piped.raw(#"{"beat":2}"#); r = piped.finish()
    #expect(r.code == 0 && h.host.calls.last?.params["beat"] as? Int == 2 && h.host.calls.last?.agent == "Shell")
    for bad in [["call", "nope"], ["call", "get_state", "{"], ["dance"], ["call", "get_state", #"{"x":1}"#]] {
      r = try Tool(h.url, bad).finish()
      #expect(r.code != 0 && r.out.isEmpty && !r.err.isEmpty)
    }
    #expect(try Tool(h.url, ["help"]).finish().out.contains("wait_for_event"))
    let e = try Tool(h.url, ["events", "note.added"])
    try await Task.sleep(nanoseconds: 700_000_000)
    h.server.emit(AgentEvent(.textSettled)); h.server.emit(AgentEvent(.noteAdded, ["id": "1"])); h.server.emit(AgentEvent(.noteAdded, ["id": "2"]))
    #expect(["1", "2"] == [e.read(), e.read()].compactMap { ($0?["payload"] as? [String: String])?["id"] })
    h.server.stop()
    #expect(e.finish().code == 1)
  }

  @Test func theWriterAsksAndTheAgentAnswers() async throws {
    let h = try Home()
    #expect(h.server.listeningAgents.isEmpty)
    let t = try Tool(h.url, ["call", "wait_for_event", #"{"names":["writer.asked"],"timeout_seconds":20}"#], env: ["ANDTHEN_AGENT": "Muse"])
    #expect(await eventually { h.server.listeningAgents == ["Muse"] })
    h.server.emit(AgentEvent(.textSettled))
    h.server.emit(AgentEvent(.writerAsked, ["note_id": "q1", "to": "Muse", "text": "Too slow?", "quote": "The kettle clicked."]))
    let r = t.finish()
    #expect(r.code == 0 && r.out.contains("q1") && r.out.contains("Too slow?"))
    #expect(h.server.listeningAgents == ["Muse"])            // still there while it thinks
    #expect(try Tool(h.url, ["call", "reply_to_note", #"{"note_id":"q1","text":"No. Let it boil."}"#], env: ["ANDTHEN_AGENT": "Muse"]).finish().code == 0)
    #expect(h.host.calls.last?.method == "reply_to_note" && h.host.calls.last?.agent == "Muse" && h.host.calls.last?.params["note_id"] as? String == "q1")
  }
  @Test func onlyAgentsThatHearQuestionsAreOffered() async throws {
    let h = try Home()
    let t = try Tool(h.url, ["call", "wait_for_event", #"{"names":["panel.drawn"],"timeout_seconds":1}"#], env: ["ANDTHEN_AGENT": "Deaf"])
    _ = t.finish()
    #expect(h.server.listeningAgents.isEmpty)
    let l = Listeners(grace: 0.05); l.arrive("A"); #expect(l.names == ["A"]); l.leave("A", gone: false)
    try await Task.sleep(nanoseconds: 100_000_000); #expect(l.names.isEmpty)
    l.arrive("B"); l.leave("B", gone: true); #expect(l.names.isEmpty)
  }

  @Test func checksArguments() throws {
    func check(_ tool: String, _ a: [String: Any]) throws -> [String: Any] { try #require(AgentTools.named(tool)).check(a) }
    #expect(try check("read_draft", ["beat": 3.0, "id": NSNull()])["beat"] as? Int == 3)
    for (tool, a) in [("read_draft", ["beat": -1]), ("read_draft", ["beat": true]), ("read_draft", ["beat": 1e300]), ("set_agent_view", ["on": 1]), ("use_lens", ["lens": "xray"]),
                      ("set_panel_art", ["beat": 0, "alt": "x"]), ("set_panel_art", ["beat": 0, "alt": "x", "svg": ["back": "<g/>"]]), ("get_state", ["a": 1]),
                      ("set_panel_art", ["beat": 0, "alt": "x", "image_path": "/no/such.png"]), ("wait_for_event", ["names": ["x"]])] as [(String, [String: Any])] {
      #expect(throws: ATError.self, "\(tool) \(a)") { try check(tool, a) }
    }
    let relative = try check("set_panel_art", ["beat": 0, "alt": "x", "mood": "#aabbcc", "image_path": "./"])["image_path"] as? String
    #if os(Windows)
    #expect(relative?.dropFirst().hasPrefix(":") == true)      // C:/…
    #else
    #expect(relative?.hasPrefix("/") == true)
    #endif
    #expect(try check("suggest_for_story", ["text": "She may be lying.", "standing": "inferred"]).count == 2)
    for bad: [String: Any] in [["text": "x", "standing": "established"], ["text": "x"], ["standing": "open"], ["text": "x", "standing": "open", "confirm": true]] {
      #expect(throws: ATError.self) { try check("suggest_for_story", bad) }
    }
    for t in AgentTools.all { #expect(JSONSerialization.isValidJSONObject(t.definition)) }
  }

  #if os(macOS)      // on Windows a picture that is too large is described, not shrunk
  @Test func shrinksHugePictures() throws {
    let h = try Home(start: false), f = h.url.appendingPathComponent("big.png")
    let c = CGContext(data: nil, width: 3000, height: 2000, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let d = CGImageDestinationCreateWithURL(f as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, c.makeImage()!, nil); CGImageDestinationFinalize(d)
    let small = try #require(MCPServer.picture(f.path)), s = CGImageSourceCreateWithData(small as CFData, nil)!
    #expect((CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any])?[kCGImagePropertyPixelWidth] as? Int == 1800)
    try Data("no".utf8).write(to: f)
    #expect(MCPServer.picture(f.path) == nil)
  }
  #endif
}
