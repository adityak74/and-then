import Foundation
#if canImport(ImageIO)
import ImageIO
import UniformTypeIdentifiers
#endif
import ATCore

/// MCP over stdio. Serves both the stateless protocol (2026-07-28: version and client in each request's `_meta`,
/// `server/discover`) and the older ones that begin with `initialize`.
public final class MCPServer: @unchecked Sendable {
  static let modern = "2026-07-28", legacy = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
  static let info: [String: Any] = ["name": "and-then", "title": "And Then", "version": "0.1.0"]
  private static let meta = "io.modelcontextprotocol/"

  private let client: BridgeClient, input: Int32, output: Int32
  private let lock = NSLock(), outLock = NSLock()
  private var agent: String
  private var tasks: [String: Task<Void, Never>] = [:]

  public convenience init(client: BridgeClient, agentFallback: String) { self.init(client: client, agentFallback: agentFallback, input: 0, output: 1) }
  init(client: BridgeClient, agentFallback: String, input: Int32, output: Int32) {
    self.client = client; agent = Wire.agentName(agentFallback); self.input = input; self.output = output
  }

  /// Returns when stdin closes, after giving running calls two seconds to answer.
  public func run() async {
    await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
      Thread.detachNewThread { [self] in
        var reader = LineReader(fd: input)
        reading: while true {
          switch reader.next() {
          case .end: break reading
          case .tooLong: fail(NSNull(), -32600, "That message is larger than \(Wire.maxMessage >> 20) MB.")
          case .line(let d) where !Wire.isBlank(d):
            guard let any = try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed) else { fail(NSNull(), -32700, "That line is not valid JSON."); continue }
            // 2025-03-26 allows batches; each member is answered on its own line.
            for m in any as? [Any] ?? [any] { receive(m) }
          case .line: continue
          }
        }
        k.resume()
      }
    }
    for _ in 0..<100 where running > 0 { try? await Task.sleep(nanoseconds: 20_000_000) }
    let left = locked { Array(tasks.values) }
    left.forEach { $0.cancel() }
  }

  private var running: Int { locked { tasks.count } }
  private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }

  // MARK: Messages

  /// What a request's `_meta` said about it.
  private struct Caller { var modern: Bool, agent: String }

  private func receive(_ any: Any) {
    guard let m = any as? [String: Any], let method = m["method"] as? String else {
      if let m = any as? [String: Any], m["result"] != nil || m["error"] != nil { return }   // a reply; we never ask anything
      return fail((any as? [String: Any])?["id"] ?? NSNull(), -32600, "A request needs \"jsonrpc\", \"id\" and \"method\".")
    }
    let params = m["params"] as? [String: Any] ?? [:]
    guard let id = m["id"], id is String || id is NSNumber else {
      if m["id"] != nil { return fail(NSNull(), -32600, "The request id must be a string or a number.") }
      if method == "notifications/cancelled", let gone = params["requestId"] { locked { tasks.removeValue(forKey: Self.key(gone)) }?.cancel() }
      return
    }
    let extra = params["_meta"] as? [String: Any] ?? [:]
    var who = Caller(modern: false, agent: locked { agent })
    if let version = extra[Self.meta + "protocolVersion"] as? String, method != "initialize" {
      guard version == Self.modern else {
        return fail(id, -32022, "Unsupported protocol version", ["supported": [Self.modern], "requested": version])
      }
      guard extra[Self.meta + "clientCapabilities"] is [String: Any] else { return fail(id, -32602, "_meta needs \(Self.meta)clientCapabilities.") }
      who.modern = true
      if let c = extra[Self.meta + "clientInfo"] as? [String: Any] { who.agent = Self.name(of: c) ?? who.agent }
    }
    let caller = who

    switch method {
    case "initialize":
      if let c = params["clientInfo"] as? [String: Any], let n = Self.name(of: c) { locked { agent = n } }
      let asked = params["protocolVersion"] as? String ?? ""
      reply(id, ["protocolVersion": Self.legacy.contains(asked) ? asked : Self.legacy[0], "capabilities": Self.capabilities,
                 "serverInfo": Self.info, "instructions": AgentTools.instructions], caller)
    case "server/discover":
      guard caller.modern else { return fail(id, -32602, "_meta needs \(Self.meta)protocolVersion and \(Self.meta)clientCapabilities.") }
      reply(id, ["supportedVersions": [Self.modern], "capabilities": Self.capabilities, "instructions": AgentTools.instructions], caller, cache: 3_600_000)
    case "ping": reply(id, [:], caller)
    case "tools/list": reply(id, ["tools": AgentTools.all.map(\.definition)], caller, cache: 3_600_000)
    case "resources/list": reply(id, ["resources": Self.resources], caller, cache: 3_600_000)
    case "resources/templates/list": reply(id, ["resourceTemplates": [Any]()], caller, cache: 3_600_000)
    case "resources/read":
      guard let uri = params["uri"] as? String, Self.resources.contains(where: { $0["uri"] as? String == uri }) else {
        return fail(id, caller.modern ? -32602 : -32002, "There is no such resource. See resources/list.")
      }
      work(id) { [self] in
        do {
          let r = try await client.callOpeningApp(uri == "andthen://draft" ? "read_draft" : "get_state", agent: caller.agent)
          let isDraft = uri == "andthen://draft"
          let text = isDraft ? r["text"] as? String ?? "" : Self.string(r)
          reply(id, ["contents": [["uri": uri, "mimeType": isDraft ? "text/markdown" : "application/json", "text": text]]], caller, cache: 0)
        } catch { if !Task.isCancelled { fail(id, -32603, Wire.sentence(error)) } }
      }
    case "tools/call":
      guard let name = params["name"] as? String, let tool = AgentTools.named(name) else {
        return fail(id, -32602, "Unknown tool: \(params["name"] as? String ?? "none given"). See tools/list.")
      }
      guard params["arguments"] == nil || params["arguments"] is NSNull || params["arguments"] is [String: Any] else { return fail(id, -32602, "\"arguments\" must be an object.") }
      let arguments = params["arguments"] as? [String: Any] ?? [:]
      work(id) { [self] in
        var content: [[String: Any]], isError = false
        do {
          content = Self.content(tool.name, try await client.callOpeningApp(tool.name, tool.check(arguments), agent: caller.agent))
        } catch { content = [["type": "text", "text": Wire.sentence(error)]]; isError = true }
        if !Task.isCancelled { reply(id, ["content": content, "isError": isError], caller) }
      }
    default: fail(id, -32601, "Method not found: \(method)")
    }
  }

  private func work(_ id: Any, _ body: @escaping @Sendable () async -> Void) {
    let key = Self.key(id)
    lock.lock(); defer { lock.unlock() }
    guard tasks[key] == nil else { return DispatchQueue.global().async { [self] in fail(id, -32600, "That request id is already in use.") } }
    tasks[key] = Task { [self] in
      await body()
      if !Task.isCancelled { locked { tasks[key] = nil } }
    }
  }

  // MARK: Replies

  private func reply(_ id: Any, _ result: [String: Any], _ caller: Caller, cache: Int? = nil) {
    var r = result
    if caller.modern {
      r["resultType"] = "complete"
      r["_meta"] = [Self.meta + "serverInfo": Self.info]
      if let cache { r["ttlMs"] = cache; r["cacheScope"] = cache > 0 ? "public" : "private" }
    }
    send(["jsonrpc": "2.0", "id": id, "result": r])
  }
  private func fail(_ id: Any, _ code: Int, _ message: String, _ data: [String: Any]? = nil) {
    var e: [String: Any] = ["code": code, "message": message]
    if let data { e["data"] = data }
    send(["jsonrpc": "2.0", "id": id, "error": e])
  }
  private func send(_ m: [String: Any]) {
    guard let d = Wire.line(m) else { return }
    outLock.lock(); defer { outLock.unlock() }
    _ = Wire.writeAll(output, d)
  }

  // MARK: Shapes

  private static let capabilities: [String: Any] = ["tools": [String: Any](), "resources": [String: Any]()]
  static let resources: [[String: Any]] = [
    ["uri": "andthen://draft", "name": "draft", "title": "The open draft", "description": "The text the writer has open, exactly as written.", "mimeType": "text/markdown"],
    ["uri": "andthen://state", "name": "state", "title": "What is open", "description": "The same as the get_state tool.", "mimeType": "application/json"],
  ]

  private static func key(_ id: Any) -> String { (id is String ? "s" : "n") + "\(id)" }
  private static func string(_ o: [String: Any]) -> String { Wire.json(o).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }

  static func name(of client: [String: Any]) -> String? {
    if let t = client["title"] as? String, !t.trimmingCharacters(in: .whitespaces).isEmpty { return Wire.agentName(t) }
    guard let n = client["name"] as? String, !n.isEmpty else { return nil }
    let known = ["claude-code": "Claude Code", "claude-ai": "Claude", "codex-mcp-client": "Codex", "codex": "Codex", "cursor-vscode": "Cursor"]
    return Wire.agentName(known[n.lowercased()] ?? n)
  }

  /// JSON text, except that the draft comes as itself (so quotes can be copied from it) and the window as a picture.
  private static func content(_ tool: String, _ r: [String: Any]) -> [[String: Any]] {
    if tool == "read_draft", let t = r["text"] as? String { return [["type": "text", "text": t]] }
    var c: [[String: Any]] = [["type": "text", "text": string(r)]]
    if tool == "look_at_app" {
      if let p = r["png_path"] as? String, let png = picture(p) { c.append(["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"]) }
      else { c.append(["type": "text", "text": "The picture could not be read from that path."]) }
    }
    return c
  }

  /// The PNG itself, or a smaller one when models would refuse its size.
  static func picture(_ path: String) -> Data? {
    #if os(Windows)
    // The app already saves its picture small enough; anything larger is not worth sending.
    guard let d = FileManager.default.contents(atPath: path), d.count <= 3_000_000, d.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return nil }
    return d
    #else
    guard let d = FileManager.default.contents(atPath: path), let src = CGImageSourceCreateWithData(d as CFData, nil),
          let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
    if d.count <= 3_000_000, max(w, h) <= 2000, CGImageSourceGetType(src) == UTType.png.identifier as CFString { return d }
    for side in [1800, 1200, 800] {
      let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side]
      let out = NSMutableData()
      guard let small = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary),
            let dst = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
      CGImageDestinationAddImage(dst, small, nil)
      if CGImageDestinationFinalize(dst), out.count <= 3_000_000 { return out as Data }
    }
    return nil
    #endif
  }
}
