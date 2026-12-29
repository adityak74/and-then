import Foundation
#if os(Windows)
import CWin
#else
import Network
#endif
import Testing
import ATCore
@testable import ATStudio

#if os(Windows)
/// Stands in for Ollama: answers each path with what it is given and remembers what was asked.
private final class FakeOllama: @unchecked Sendable {
  let lock = NSLock(), answers: [String: (Int, String)], url: URL
  private var asked: [String: [String: Any]] = [:]
  private let socket: Int32
  init(_ answers: [String: (Int, String)]) async throws {
    self.answers = answers
    var port: UInt16 = 0
    socket = cw_listen_loopback(&port); url = URL(string: "http://127.0.0.1:\(port)")!
    let s = socket
    Thread.detachNewThread { [weak self] in
      while self != nil {
        let c = cw_accept(s, 100)
        if c == -1 { return }
        if c >= 0 { Thread.detachNewThread { [weak self] in self?.serve(c) } }
      }
      cw_close(s)
    }
  }
  func body(_ path: String) -> [String: Any]? { lock.withLock { asked[path] } }
  private func serve(_ c: Int32) {
    defer { cw_close(c) }
    var all = Data(), b = [UInt8](repeating: 0, count: 65_536)
    while true {
      let n = cw_read(c, &b, Int32(b.count))
      guard n > 0 else { return }
      all.append(contentsOf: b[..<Int(n)])
      guard let gap = all.range(of: Data("\r\n\r\n".utf8)) else { continue }
      let head = String(decoding: all[..<gap.lowerBound], as: UTF8.self)
      let length = head.lowercased().components(separatedBy: "content-length: ").dropFirst().first.flatMap { Int($0.prefix { $0.isNumber }) } ?? 0
      guard all.count - gap.upperBound >= length else { continue }
      let path = head.split(separator: " ")[1].description
      lock.withLock { asked[path] = (try? JSONSerialization.jsonObject(with: Data(all[gap.upperBound...]))) as? [String: Any] ?? [:] }
      guard let (status, reply) = answers[path] else { while cw_gone(c) == 0 { Thread.sleep(forTimeInterval: 0.02) }; return }      // no answer: a model that never finishes
      let out = Array("HTTP/1.1 \(status) X\r\nContent-Type: application/json\r\nContent-Length: \(reply.utf8.count)\r\nConnection: close\r\n\r\n\(reply)".utf8)
      _ = cw_write(c, out, Int32(out.count)); cw_shutdown(c)
      return
    }
  }
}
#else
/// Stands in for Ollama: answers each path with what it is given and remembers what was asked.
private final class FakeOllama: @unchecked Sendable {
  let lock = NSLock(), answers: [String: (Int, String)]
  private var asked: [String: [String: Any]] = [:]
  private let listener: NWListener
  var url: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")! }
  init(_ answers: [String: (Int, String)]) async throws {
    self.answers = answers
    let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    listener = try NWListener(using: p)
    listener.newConnectionHandler = { [weak self] c in c.start(queue: .global()); self?.read(c, Data()) }
    await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
      listener.stateUpdateHandler = { [listener] s in if case .ready = s { listener.stateUpdateHandler = nil; k.resume() } }
      listener.start(queue: .global())
    }
  }
  deinit { listener.cancel() }
  func body(_ path: String) -> [String: Any]? { lock.withLock { asked[path] } }
  private func read(_ c: NWConnection, _ had: Data) {
    c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [self] d, _, end, _ in
      let all = had + (d ?? Data()), text = String(decoding: all, as: UTF8.self)
      guard let gap = all.range(of: Data("\r\n\r\n".utf8)) else { if !end { read(c, all) }; return }
      let head = String(decoding: all[..<gap.lowerBound], as: UTF8.self).lowercased()
      let length = head.components(separatedBy: "content-length: ").dropFirst().first.flatMap { Int($0.prefix { $0.isNumber }) } ?? 0
      guard all.count - gap.upperBound >= length else { if !end { read(c, all) }; return }
      let path = text.split(separator: " ")[1].description
      lock.withLock { asked[path] = (try? JSONSerialization.jsonObject(with: all[gap.upperBound...])) as? [String: Any] ?? [:] }
      guard let (status, reply) = answers[path] else { return }      // no answer: a model that never finishes
      c.send(content: Data("HTTP/1.1 \(status) X\r\nContent-Type: application/json\r\nContent-Length: \(reply.utf8.count)\r\nConnection: close\r\n\r\n\(reply)".utf8), completion: .contentProcessed { _ in c.cancel() })
    }
  }
}
#endif
private let tags = #"{"models":[{"name":"tale:8b","size":8700000000,"capabilities":["completion","thinking"]},{"name":"big:cloud","size":300,"remote_host":"https://ollama.com:443","capabilities":["completion"]},{"name":"embed:latest","size":9,"capabilities":["embedding"]},{"name":"older:7b","size":5}]}"#
private func chat(_ content: String, _ why: String = "stop") -> (Int, String) {
  (200, String(decoding: try! JSONSerialization.data(withJSONObject: ["message": ["role": "assistant", "content": content], "done": true, "done_reason": why]), as: UTF8.self))
}
private func ollama(_ answer: (Int, String)?, show: (Int, String) = (200, #"{"capabilities":["completion","thinking"]}"#), ps: String = #"{"models":[]}"#) async throws -> FakeOllama {
  var a = ["/api/tags": (200, tags), "/api/show": show, "/api/ps": (200, ps)]; a["/api/chat"] = answer
  return try await FakeOllama(a)
}
private func studio(_ f: FakeOllama, _ model: String = "tale:8b", think: Bool? = nil, artist: ModelSettings.Provider? = nil) -> Studio {
  var s = ModelSettings(provider: .local, model: model); s.think = think; s.artist = artist
  return Studio(local: LocalModels(server: f.url)) { [s] in s }
}
private func request(_ l: Lens) -> LensRequest { LensRequest(lens: l, passage: "Mara put out two cups.", before: "", after: "", title: "Cups", kind: .story, ask: "") }
private func failure(_ body: () async throws -> Void) async -> String { do { try await body(); return "" } catch { return error.localizedDescription } }

@Suite struct LocalTests {
  @Test func listsOnlyWhatRunsHere() async throws {
    let f = try await ollama(nil)
    let l = try await LocalModels(server: f.url).list()
    #expect(l.map(\.name) == ["older:7b", "tale:8b"] && l.map(\.thinks) == [false, true])
  }
  @Test func looks() async throws {
    let f = try await ollama(chat(#"{"question":"Who is the second cup for?"}"#), ps: #"{"models":[{"name":"tale:8b","context_length":65536}]}"#)
    #expect(try await studio(f).look(request(.question)).items.first?.text == "Who is the second cup for?")
    let b = try #require(f.body("/api/chat")), o = b["options"] as? [String: Any]
    #expect(b["model"] as? String == "tale:8b" && b["think"] as? Bool == false && b["stream"] as? Bool == false && b["format"] is [String: Any])
    #expect(o?["num_ctx"] as? Int == 65536)      // a loaded model is not loaded again
  }
  @Test func thinksOnlyWhenItCan() async throws {
    let f = try await ollama(chat(#"<think>{"question":"no"}</think> {"question":"Whose cup?"}"#))
    #expect(try await studio(f, think: true).look(request(.question)).items.first?.text == "Whose cup?")
    #expect(f.body("/api/chat")?["think"] as? Bool == true)
    let plain = try await ollama(chat(#"{"question":"Whose?"}"#), show: (200, #"{"capabilities":["completion"]}"#))
    _ = try await studio(plain, think: true).look(request(.question))
    #expect(plain.body("/api/chat")?["think"] == nil)
  }
  @Test func factsAreNeverSettledFromMemory() async throws {
    let f = try await ollama(chat(#"{"claims":[{"claim":"Tea boils at 100","verdict":"holds","note":"It does.","sources":[{"title":"Made up","url":"https://example.com/tea"}]}],"nothing_to_check":""}"#))
    let i = try #require(try await studio(f).look(request(.factcheck)).items.first)
    #expect(i.verdict == "unclear" && i.sources?.isEmpty == true)
  }
  @Test func problemsSayWhatToDo() async throws {
    let gone = try await ollama(nil, show: (404, #"{"error":"model not found"}"#))
    #expect(await failure { _ = try await studio(gone).look(request(.question)) }.contains("not on \(Machine.this)"))
    #expect(await failure { _ = try await studio(gone, "").look(request(.question)) }.contains("Choose a model"))
    let away = try await ollama(chat(#"{"question":"x"}"#), show: (200, #"{"remote_host":"https://ollama.com:443","capabilities":["completion"]}"#))
    #expect(await failure { _ = try await studio(away).look(request(.question)) }.contains("does not run on \(Machine.this)"))
    #expect(away.body("/api/chat") == nil)      // nothing was sent
    let long = try await ollama(chat("", "length"))
    #expect(await failure { _ = try await studio(long, think: true).look(request(.question)) }.contains("Think First"))
    let full = try await ollama((500, #"{"error":"model requires more system memory"}"#))
    #expect(await failure { _ = try await studio(full).look(request(.question)) }.contains("free memory"))
    let off = LocalModels(server: URL(string: "http://127.0.0.1:9")!)
    #expect(await failure { _ = try await off.list() }.contains("Ollama is not running"))
  }
  @Test func cancelling() async throws {
    let f = try await ollama(nil), s = studio(f)
    let t = Task { try await s.look(request(.question)) }
    while f.body("/api/chat") == nil { try await Task.sleep(nanoseconds: 10_000_000) }
    t.cancel()
    await #expect(throws: CancellationError.self) { try await t.value }
  }
  @Test func status() async throws {
    let f = try await ollama(nil)
    #expect(await studio(f).status().ready); #expect(await !studio(f, "nope").status().ready); #expect(await !studio(f, "big:cloud").status().ready)
    #expect(await studio(f, artist: .claude).status().message.contains("except what is drawn"))
  }
  @Test func whoDraws() async throws {
    let f = try await ollama(nil), beat = Beat(id: 0, chapter: 0, range: NSRange(location: 0, length: 9), text: "Two cups.")
    #expect(await failure { _ = try await studio(f).draw(beat: beat, project: Project(title: "", kind: .story), before: "", style: .gouache) }.contains("Drawing is off"))
    var s = ModelSettings(provider: .local, model: "tale:8b")
    #expect(!s.draws); s.artist = .local; #expect(s.draws && s.forDrawing.model == "tale:8b")
    s.artist = .claude; #expect(s.forDrawing.provider == .claude && s.forDrawing.model == "opus")
    #expect(ModelSettings(provider: .codex).draws)
  }
  @Test func settingsFromOlderVersionsOpen() throws {
    let s = try JSONDecoder().decode(ModelSettings.self, from: Data(#"{"provider":"codex","model":"","customCommand":"x"}"#.utf8))
    #expect(s.provider == .codex && s.customCommand == "x" && s.think == nil && s.draws)
  }
}
