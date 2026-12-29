import ATCore
import ATStory
import Foundation

/// The living story of the open piece. StoryModel lives on Swift's main thread, so everything here goes there.
@MainActor final class Teller {
  static let shared = Teller()
  private(set) var story: StoryModel?
  private var due = false

  func open(_ p: Project, folder: URL, settings: Box<ModelSettings>, readsAlong: Bool) {
    close()
    let s = StoryModel(folder: folder, project: p, settings: { settings.get() })
    s.readsAlong = readsAlong
    #if os(Windows)
    s.onChange = { [weak self] in MainActor.assumeIsolated { self?.changed() } }
    #endif
    story = s
    changed()
  }
  func close() {
    #if os(Windows)
    story?.onChange = nil
    #endif
    story?.stop(); story?.flush(); story = nil
  }
  /// Many values change together, so the panel is told once they have settled.
  func changed() {
    guard !due else { return }
    due = true
    Task { try? await Task.sleep(for: .milliseconds(60)); due = false; if let s = story { Core.shared.tell("story", ["story": s.panel()]) } }
  }
}

extension Core {
  func withCast(_ p: Project) async -> Project {
    await MainActor.run {
      guard let s = Teller.shared.story, s.project.id == p.id, case let told = s.castForPanels(), !told.isEmpty else { return p }
      var q = p
      q.cast = told + p.cast.filter { c in !told.contains { $0.name.caseInsensitiveCompare(c.name) == .orderedSame } }
      return q
    }
  }
  static let storySlow: [String: Slow] = [
    "storyOpen": { c, p in
      let project: Project = try p.value("project"), folder = c.store.library.appendingPathComponent(project.id, isDirectory: true), along = p.flag("readsAlong")
      await Teller.shared.open(project, folder: folder, settings: c.settings, readsAlong: along)
      return true
    },
    "storyClose": { _, _ in await Teller.shared.close(); return true },
    "storyText": { _, p in
      let t = try p.string("text"), s = Beats.split(t, kind: try p.value("kind"))
      await Teller.shared.heard(t, s.chapters, s.beats)
      return true
    },
    "storyAgent": { _, p in try await Teller.shared.agent(p).all },
    // Everything the writer can do in the panel: {"do": what, …}.
    "storyDo": { _, p in try await Teller.shared.act(p); return true },
  ]
}

extension Teller {
  func heard(_ t: String, _ chapters: [Chapter], _ beats: [Beat]) { story?.textChanged(t, chapters: chapters, beats: beats) }
  func agent(_ p: Params) throws -> Params {
    guard let s = story else { throw ATError("No piece is open. Use list_projects and open_project first.") }
    return Params(try s.handle(method: p.string("method"), params: p.all["params"] as? Object ?? [:], agent: p.string("agent")))
  }
  func act(_ p: Params) throws {
    guard let s = story else { return }
    let id = p.maybe("id") ?? "", text = p.maybe("text") ?? "", to = p.maybe("to")
    switch try p.string("do") {
    case "settle": try s.settle(beat: p.int("beat"))
    case "readsAlong": s.readsAlong = p.flag("on")
    case "project": s.project = try p.value("project")
    case "select": s.selection = to
    case "catchUp": s.catchUp()
    case "tryAgain": s.tryAgain()
    case "stop": s.stop()
    case "reload": s.reload()
    case "flush": s.flush()
    case "mentor": s.askMentor()
    case "possibilities": s.askPossibilities(about: to)
    case "keep": s.keep(id)
    case "putAside": s.putAside(id)
    case "rename": s.rename(id, to: text)
    case "describe": s.describe(id, as: text)
    case "add": s.add(text, as: StoryModel.Addition(rawValue: p.maybe("as") ?? "") ?? .fact, to: to)
    case "addElement": if let new = s.addElement(try p.value("kind"), name: text) { s.selection = new }
    case "confirm": s.confirm(id)
    case "dismiss": s.dismiss(id)
    case "restore": s.restore(id)
    case "edit": s.edit(id, text: text)
    case "openNotice": s.openNotice()
    case "merge": s.merge(id, into: to ?? "")
    default: throw ATError("The story cannot do that.")
    }
  }
}
