import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ATCore

/// Models that run on this Mac, through Ollama. Nothing here talks to any other computer.
public struct LocalModels: Sendable {
  public struct Model: Equatable, Sendable { public var name: String, size: Int64, thinks: Bool }
  var server = URL(string: "http://127.0.0.1:11434")!
  public init() {}
  init(server: URL) { self.server = server }
  #if os(Windows)
  private static let short = 5.0
  #else
  private static let short = 10.0
  #endif

  /// What is installed, by name. Leaves out Ollama's cloud models, which would send the draft away, and models that cannot chat.
  public func list() async throws -> [Model] {
    let all = try await call("api/tags", nil, Self.short)["models"] as? [[String: Any]] ?? []
    return all.compactMap { m in
      guard let name = m["name"] as? String, !Self.elsewhere(m) else { return nil }
      let can = m["capabilities"] as? [String]
      guard can?.contains("completion") ?? true else { return nil }
      return Model(name: name, size: (m["size"] as? NSNumber)?.int64Value ?? 0, thinks: can?.contains("thinking") ?? false)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
  private static let away = ATError("Ollama is not running. Open the Ollama app, then try again. You can get it from ollama.com.")
  private static func elsewhere(_ m: [String: Any]) -> Bool { ["remote_host", "remote_model"].contains { !((m[$0] as? String) ?? "").isEmpty } }

  func ask(model: String, think: Bool, system: String, prompt: String, schema: String, timeout: TimeInterval) async throws -> Data {
    guard !model.isEmpty else { throw ATError("Choose a model for \(Machine.this) in Settings.") }
    let about = try await call("api/show", ["model": model], 15, model)
    guard !Self.elsewhere(about) else { throw ATError("“\(model)” does not run on \(Machine.this). Choose another model in Settings.") }
    // Asking for less room than a loaded model has would make Ollama load it again.
    let loaded = (try? await call("api/ps", nil, 5))?["models"] as? [[String: Any]] ?? []
    let room = loaded.first { $0["name"] as? String == model }.flatMap { ($0["context_length"] as? NSNumber)?.intValue } ?? 0
    var body: [String: Any] = [
      "model": model, "stream": false, "format": try JSONSerialization.jsonObject(with: Data(schema.utf8)),
      "messages": [["role": "system", "content": system],
                   ["role": "user", "content": "\(prompt)\n\nReply with one JSON object and nothing else. It must fit this JSON schema:\n\(schema)\n"]],
      "options": ["num_ctx": max(24_576, room), "num_predict": 8_192, "temperature": 0.7]]
    if (about["capabilities"] as? [String])?.contains("thinking") == true { body["think"] = think }
    let r = try await call("api/chat", body, timeout, model)
    let said = (r["message"] as? [String: Any])?["content"] as? String ?? ""
    if let j = ModelClient.extractJSON(said, keys: ModelClient.required(schema)) { return j }
    if r["done_reason"] as? String == "length" {
      throw ATError("“\(model)” ran out of room before it answered. \(think ? "Turn off Think First in Settings, or try again." : "Try again, or choose another model in Settings.")")
    }
    throw ATError("“\(model)” gave an answer that could not be read. Try again, or choose another model in Settings.")
  }

  private func call(_ path: String, _ body: [String: Any]?, _ timeout: TimeInterval, _ model: String = "") async throws -> [String: Any] {
    var q = URLRequest(url: server.appendingPathComponent(path), timeoutInterval: timeout)
    if let body { q.httpMethod = "POST"; q.httpBody = try JSONSerialization.data(withJSONObject: body); q.setValue("application/json", forHTTPHeaderField: "Content-Type") }
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = timeout; c.timeoutIntervalForResource = timeout; c.connectionProxyDictionary = [:]
    let session = URLSession(configuration: c); defer { session.finishTasksAndInvalidate() }
    let data: Data, reply: URLResponse
    do { (data, reply) = try await session.data(for: q) } catch let e as URLError {
      switch e.code {
      case .cancelled: throw CancellationError()
      #if os(Windows)
      case .timedOut where timeout <= 15: throw Self.away      // Windows keeps knocking at a closed door until the time is up
      #endif
      case .timedOut: throw CommandFailure.timedOut
      default: throw Self.away
      }
    }
    let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    let status = (reply as? HTTPURLResponse)?.statusCode ?? 0
    if status == 200, let o { return o }
    if status == 404 { throw ATError("“\(model)” is not on \(Machine.this). Choose another model in Settings.") }
    let why = (o?["error"] as? String ?? "").lowercased()
    if why.contains("memory") { throw ATError("There is not enough free memory for “\(model)”. Close some apps, or choose a smaller model in Settings.") }
    throw ATError("Ollama could not run “\(model)”. Try it in Terminal with “ollama run \(model)” to see why.")
  }
}
