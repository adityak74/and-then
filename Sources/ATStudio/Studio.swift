import Foundation
import ATCore

public final class Studio: StudioServing {
  private let settings: @Sendable () -> ModelSettings
  private let local: LocalModels
  public convenience init(settings: @escaping @Sendable () -> ModelSettings) { self.init(local: LocalModels(), settings: settings) }
  init(local: LocalModels, settings: @escaping @Sendable () -> ModelSettings) { self.local = local; self.settings = settings }

  public func look(_ request: LensRequest) async throws -> LensResult {
    guard !request.passage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ATError("There is nothing here to look at yet. Write a line first.") }
    if request.lens == .ask, request.ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw ATError("Type a question first.") }
    let client = ModelClient(settings: settings(), local: local), web = request.lens == .factcheck
    let answer = try await client.ask(system: Lenses.system(request), prompt: Lenses.prompt(request, web: [.claude, .codex].contains(client.settings.provider)),
                                      schema: Lenses.schema(request.lens), web: web, timeout: Lenses.timeout(request.lens))
    let result = try Lenses.result(answer, for: request)
    return web && client.settings.provider == .codex ? await Lenses.followed(result) : result
  }

  public func draw(beat: Beat, project: Project, before: String, style: PanelStyle) async throws -> (panel: Panel, cast: [CastEntry]) {
    guard beat.text.contains(where: \.isLetter) else { throw ATError("There is nothing to draw here yet. Write a line first.") }
    guard settings().draws else { throw ATError("Drawing is off. Choose who draws in Settings, under Assistant.") }
    let client = ModelClient(settings: settings().forDrawing, local: local)
    let system = Drawing.system(style: style, kind: project.kind), prompt = Drawing.prompt(beat: beat, project: project, before: before)
    func attempt(_ note: String) async throws -> (Drawing.Raw, [String]) {
      let a = try await client.ask(system: system, prompt: prompt + note, schema: Drawing.schema, timeout: 300)
      guard let raw = try? JSONDecoder().decode(Drawing.Raw.self, from: a.json) else { throw Unusable("The answer did not fit the JSON schema.") }
      do { return (raw, try Drawing.layers(raw)) } catch let e as ATError { throw Unusable(e.message) }
    }
    var got: (raw: Drawing.Raw, layers: [String])
    do { got = try await attempt("") } catch let first as Unusable {
      do { got = try await attempt("\nAn earlier drawing of this could not be used. \(first.why) Draw it again and avoid that.\n") }
      catch let second as Unusable { throw ATError("The drawing could not be used, twice. \(second.why) Try again.") }
    }
    let alt = Lenses.undash((got.raw.alt ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    let quote = Quote.verified(got.raw.quote, in: beat.text)
    var panel = Panel(beatText: beat.text, style: style, quote: quote, alt: alt.isEmpty ? quote : alt, mood: Drawing.mood(got.raw.mood) ?? "",
                      back: got.layers[0], mid: got.layers[1], front: got.layers[2],
                      artist: client.settings.provider == .custom ? "custom" : client.settings.provider.rawValue)
    if panel.mood.isEmpty { panel.mood = PanelArt.averageColour(panel) ?? "#8A93A0" }
    return (panel, Drawing.newCast(got.raw.cast, existing: project.cast))
  }
  private struct Unusable: Error { var why: String; init(_ w: String) { why = w } }

  /// One question from another module, answered as a JSON object that fits `schema`. Nothing in the answer has been checked.
  public func answer(system: String, prompt: String, schema: String, timeout: TimeInterval) async throws -> Data {
    try await ModelClient(settings: settings(), local: local).ask(system: system, prompt: prompt, schema: schema, timeout: timeout).json
  }

  public func status() async -> (ready: Bool, message: String) {
    let s = settings(), client = ModelClient(settings: s, local: local)
    if s.provider == .local {
      do {
        let have = try await local.list()
        if have.isEmpty { return (false, "Ollama has no models yet. Get one in Terminal, for example with “ollama pull qwen3:8b”.") }
        if s.model.isEmpty { return (false, "Choose a model.") }
        return have.contains { $0.name == s.model } ? (true, "Ready. Your writing stays on \(Machine.this)\(s.artist == nil || s.artist == .local ? "." : ", except what is drawn.")") : (false, "“\(s.model)” is not on \(Machine.this). Choose another model.")
      } catch let e as ATError { return (false, e.message) } catch { return (false, "Ollama did not answer. Quit it, open it again, then try again.") }
    }
    if s.provider == .custom {
      return s.customCommand.trimmingCharacters(in: .whitespaces).isEmpty ? (false, "No command is set. Add one in Settings.") : (true, "Ready, using your own command.")
    }
    do {
      let exe = try await client.executable()
      let r = try await CommandRunner.run(exe, s.provider == .claude ? ["auth", "status"] : ["login", "status"], environment: CommandRunner.environment(), timeout: 20)
      let said = (r.output + r.errors).lowercased().filter { !$0.isWhitespace }
      if r.status != 0 || said.contains("\"loggedin\":false") || said.contains("notloggedin") {
        return (false, ModelClient.explain(s.provider, "not logged in", model: "").message)
      }
      return (true, "Ready, using \(client.name) with your own sign-in.")
    } catch let e as ATError { return (false, e.message) } catch { return (false, "\(client.name) did not answer. Open Terminal and check that it starts.") }
  }
}
