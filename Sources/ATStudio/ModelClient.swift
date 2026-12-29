import Foundation
import ATCore

/// One question to whichever model the writer has set up, answered as a JSON object that fits `schema`.
struct ModelClient: Sendable {
  struct Answer { var json: Data; var seenURLs: Set<String>? }   // seenURLs: what the web search really returned, when known
  let settings: ModelSettings
  var local = LocalModels()
  var name: String { Self.name(settings.provider) }
  static func name(_ p: ModelSettings.Provider) -> String { p == .claude ? "Claude" : p == .codex ? "Codex" : p == .local ? "The model on \(Machine.this)" : "Your command" }
  #if os(Windows)
  static let getCodex = "npm install -g @openai/codex"
  #else
  static let getCodex = "brew install codex"
  private var zsh: URL { URL(fileURLWithPath: "/bin/zsh") }
  #endif

  func ask(system: String, prompt: String, schema: String, web: Bool = false, timeout: TimeInterval) async throws -> Answer {
    do {
      switch settings.provider {
      case .claude: return try await claude(system, prompt, schema, web, timeout)
      case .codex: return try await codex(system, prompt, schema, web, timeout)
      case .local:
        // It cannot search, so it has seen no pages: without a source, a fact check stays "unclear". Slower than a service, so it gets longer.
        let slow = max(schema == Drawing.schema ? 900 : 300, timeout)
        return Answer(json: try await local.ask(model: settings.model, think: settings.think ?? false, system: system, prompt: prompt, schema: schema, timeout: slow), seenURLs: [])
      case .custom: return try await custom(system, prompt, schema, timeout)
      }
    } catch CommandFailure.timedOut {
      throw ATError("\(name) took too long to answer. Try again, or choose a faster model in Settings.")
    } catch CommandFailure.couldNotStart(let why) {
      throw ATError("\(name) could not be started: \(why) Reinstall it, then try again.")
    }
  }

  func executable() async throws -> URL {
    let cmd = settings.provider == .codex ? "codex" : "claude"
    guard let exe = await CommandRunner.find(cmd) else {
      throw ATError(settings.provider == .codex
        ? "Codex is not installed. Install it with “\(Self.getCodex)”, run “codex” once in Terminal to sign in, then try again."
        : "Claude Code is not installed. Get it from claude.com/claude-code, run “claude” once in Terminal to sign in, then try again.")
    }
    return exe
  }

  private func claude(_ system: String, _ prompt: String, _ schema: String, _ web: Bool, _ timeout: TimeInterval) async throws -> Answer {
    var args = ["-p", "--output-format", web ? "stream-json" : "json", "--json-schema", schema, "--system-prompt", system,
                "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence", "--disable-slash-commands", "--effort", "low"]
    args += web ? ["--verbose", "--tools", "WebSearch", "--allowedTools", "WebSearch"] : ["--tools", ""]
    if !settings.model.isEmpty { args += ["--model", settings.model] }
    let r = try await CommandRunner.run(try await executable(), args, stdin: Data(prompt.utf8), environment: CommandRunner.environment(), timeout: timeout)
    return try Self.readClaude(r, web: web, model: settings.model)
  }
  static func readClaude(_ r: CommandResult, web: Bool, model: String) throws -> Answer {
    var envelope: [String: Any]?, seen = Set<String>()
    for line in web ? r.stdout.split(separator: 10).map({ Data($0) }) : [r.stdout] {
      guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
      if o["type"] as? String == "result" { envelope = o }
      else if o["type"] as? String == "user" { seen.formUnion(urls(in: String(decoding: line, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/"))) }
    }
    if r.status == 0, envelope?["is_error"] as? Bool != true, let s = envelope?["structured_output"] as? [String: Any] {
      return Answer(json: try JSONSerialization.data(withJSONObject: s), seenURLs: web ? seen : nil)
    }
    throw explain(.claude, [envelope?["result"] as? String, r.errors, envelope == nil ? r.output : nil].compactMap { $0 }.joined(separator: "\n"), model: model)
  }

  private func codex(_ system: String, _ prompt: String, _ schema: String, _ web: Bool, _ timeout: TimeInterval) async throws -> Answer {
    let box = try CommandRunner.scratchFolder(), work = box.appendingPathComponent("empty"), fm = FileManager.default
    defer { try? fm.removeItem(at: box) }
    try fm.createDirectory(at: work, withIntermediateDirectories: true)
    let shape = box.appendingPathComponent("schema.json"), answer = box.appendingPathComponent("answer.json")
    try Data(schema.utf8).write(to: shape)
    var args = ["exec", "--sandbox", "read-only", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check", "--color", "never",
                "-c", "web_search=\"\(web ? "live" : "disabled")\"", "-c", "model_reasoning_effort=\"\(schema == Drawing.schema ? "high" : "low")\"",
                "--output-schema", shape.path, "-o", answer.path]
    if !settings.model.isEmpty, !["opus", "sonnet", "haiku", "fable"].contains(settings.model) { args += ["-m", settings.model] }
    let r = try await CommandRunner.run(try await executable(), args + ["-"], stdin: Data("\(system)\n\n\(prompt)".utf8),
                                        environment: CommandRunner.environment(), folder: work, timeout: timeout)
    if r.status == 0, let d = try? Data(contentsOf: answer), let j = Self.extractJSON(String(decoding: d, as: UTF8.self)) { return Answer(json: j) }
    throw Self.explain(.codex, r.errors + "\n" + r.output, model: settings.model)
  }

  private func custom(_ system: String, _ prompt: String, _ schema: String, _ timeout: TimeInterval) async throws -> Answer {
    guard !settings.customCommand.trimmingCharacters(in: .whitespaces).isEmpty else {
      throw ATError("No command is set. Add one in Settings: it gets the question as input and prints JSON.")
    }
    let input = "\(system)\n\n\(prompt)\n\nReply with one JSON object and nothing else. It must fit this JSON schema:\n\(schema)\n"
    #if os(Windows)
    let r = try await CommandRunner.run(prompt: settings.customCommand, stdin: Data(input.utf8), environment: CommandRunner.environment(), timeout: timeout)
    #else
    let r = try await CommandRunner.run(zsh, ["-lc", settings.customCommand], stdin: Data(input.utf8), environment: CommandRunner.environment(), timeout: timeout)
    #endif
    if r.status == 0, let j = Self.extractJSON(r.output, keys: Self.required(schema)) { return Answer(json: j) }
    throw Self.explain(.custom, r.errors + "\n" + r.output, model: "", failed: r.status != 0)
  }
  static func required(_ schema: String) -> [String] {
    ((try? JSONSerialization.jsonObject(with: Data(schema.utf8))) as? [String: Any])?["required"] as? [String] ?? []
  }

  /// Finds the JSON object in whatever a command prints: bare, fenced, or surrounded by talk. Prefers one with all `keys`.
  static func extractJSON(_ text: String, keys: [String] = []) -> Data? {
    func fits(_ d: Data) -> Bool {
      guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return false }
      return keys.allSatisfy { o[$0] != nil }
    }
    let whole = Data(text.utf8)
    if fits(whole) { return whole }
    let b = Array(whole), open = UInt8(ascii: "{"), close = UInt8(ascii: "}"), quote = UInt8(ascii: "\""), slash = UInt8(ascii: "\\")
    var best: Data?, i = 0, tries = 0
    while i < b.count, tries < 400 {
      guard b[i] == open else { i += 1; continue }
      tries += 1
      var depth = 0, inString = false, j = i, end: Int?
      while j < b.count {
        let c = b[j]
        if inString { if c == slash { j += 1 } else if c == quote { inString = false } }
        else if c == quote { inString = true } else if c == open { depth += 1 } else if c == close { depth -= 1; if depth == 0 { end = j; break } }
        j += 1
      }
      if let end, case let d = Data(b[i...end]), fits(d) { best = d; i = end + 1 } else { i += 1 }   // the last fitting object is the answer
    }
    return best
  }

  static func urls(in text: String) -> Set<String> {
    let re = try! NSRegularExpression(pattern: #"https?://[^\s"'<>\\\])}]+"#)
    let n = text as NSString
    return Set(re.matches(in: text, range: NSRange(location: 0, length: n.length)).map { n.substring(with: $0.range) })
  }

  /// Turns whatever a tool printed into one sentence that says what to do.
  static func explain(_ p: ModelSettings.Provider, _ raw: String, model: String, failed: Bool = true) -> ATError {
    let t = raw.lowercased(), who = name(p)
    func has(_ words: String...) -> Bool { words.contains { t.contains($0) } }
    let signIn = p == .claude ? "Open Terminal, run “claude” and sign in, then try again."
      : p == .codex ? "Open Terminal, run “codex login”, then try again." : "Sign in to it in Terminal, then try again."
    if has("usage limit", "limit reached", "hit your limit", "rate limit", "rate_limit", "too many requests", "session limit", "weekly limit", "out of credits", "quota") {
      let re = try! NSRegularExpression(pattern: #"resets?\s+(?:at\s+)?([^\n.·|"]{2,40})"#, options: .caseInsensitive), n = raw as NSString
      let when = re.firstMatch(in: raw, range: NSRange(location: 0, length: n.length)).map { n.substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespaces) }
      return ATError("The usage limit of your \(p == .custom ? "model" : who) plan is reached. " + (when.map { "It resets \($0)." } ?? "Try again later, or choose another model in Settings."))
    }
    if has("not logged in", "/login", "login required", "not signed in", "invalid api key", "authentication_error", "authentication failed", "oauth token", "401 unauthorized", "please log in", "codex login") {
      return ATError("\(who) is not signed in. \(signIn)")
    }
    if has("unrecognized_model", "issue with the selected model", "model_not_found", "model not found", "is not supported when using codex", "unknown model") {
      return ATError("\(who) does not know the model “\(model)”. Choose another one in Settings.")
    }
    if has("overloaded", "529", "503 service") { return ATError("\(who) is very busy right now. Try again in a minute.") }
    if has("enotfound", "econnrefused", "econnreset", "etimedout", "unable to connect", "connection error", "network error", "stream disconnected", "could not resolve") {
      return ATError("\(who) could not be reached. Check the internet connection, then try again.")
    }
    if p == .custom, failed {
      if has("command not found", "is not recognized as an internal") { return ATError("Your command was not found. Check it in Settings.") }
      return ATError("Your command stopped with an error. Run it in Terminal to see why, then check it in Settings.")
    }
    return ATError("\(who) gave an answer that could not be read. Try again.")
  }
}
