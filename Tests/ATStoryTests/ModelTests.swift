import ATCore
#if canImport(Combine)
import Combine
#endif
import Foundation
import Testing
@testable import ATStory

@MainActor @Suite struct ModelTests {
  final class Calls: @unchecked Sendable { let lock = NSLock(); var prompts: [String] = [], now = 0, most = 0 }
  let calls = Calls()
  let folder: URL
  init() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("story-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }
  func model(_ answers: [String], delay: Double = 0, fail: Bool = false) -> StoryModel {
    let said = Said(answers), calls = calls
    return StoryModel(folder: folder, project: Project(title: "T", kind: .story), reader: StoryReader { _, p, _, _ in
      calls.lock.withLock { calls.prompts.append(p); calls.now += 1; calls.most = max(calls.most, calls.now) }
      defer { calls.lock.withLock { calls.now -= 1 } }
      if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
      if fail { throw ATError("offline") }
      return said.next()
    }, pace: 0.02)
  }
  func until(_ ok: () -> Bool) async -> Bool { for _ in 0..<300 { if ok() { return true }; try? await Task.sleep(for: .milliseconds(20)) }; return false }
  let first = Drafts.station.parts[0]

  @Test func readsSettledTextOnceAndSaves() async throws {
    let m = model(Answers.station)
    var lines: [String] = []
    #if canImport(Combine)
    let watching = m.$notice.sink { if let n = $0 { lines.append(n.text) } }; defer { watching.cancel() }
    #else
    m.onChange = { MainActor.assumeIsolated { if let n = m.notice, n.text != lines.last { lines.append(n.text) } } }; defer { m.onChange = nil }
    #endif
    m.write(first, .story)
    #expect(calls.prompts.isEmpty)
    m.settle(beat: 0); m.settle(beat: 0)
    #expect(await until { m.memory.elements.count >= 3 })
    #expect(await until { !lines.isEmpty } && lines[0].hasSuffix("more, new here"))
    #expect(await until { m.notice == nil })
    m.settle(beat: 0); try await Task.sleep(for: .milliseconds(300))
    #expect(calls.prompts.count == 1 && calls.prompts[0].contains("abandoned railway station"))
    m.flush()
    #expect(model([]).memory == m.memory)
    // Only what is new is sent
    m.write(first + "\n\n" + Drafts.station.parts[1], .story); m.settle(beat: m.draft.beats.count); m.settle(beat: 0); m.settle(beat: 1)
    #expect(await until { calls.prompts.count == 2 })
    let sent = calls.prompts[1].components(separatedBy: "<passage").last!
    #expect(sent.contains("grey shawl") && !sent.contains("Nobody knew his name"))
    #expect(calls.most == 1)
  }

  @Test func catchUpReportsAndStops() async throws {
    let long = (0..<60).map { i in "# Part \(i)\n\n" + (0..<90).map { "word\(i)x\($0)" }.joined(separator: " ") + "." }.joined(separator: "\n\n")
    let m = model([], delay: 0.05)
    m.write(long, .story); await m.refresh()
    #expect(m.unreadWords > 5000)
    m.catchUp()
    #expect(await until { if case .catchingUp(let d) = m.activity { return d > 0 }; return false })
    m.stop(); await m.idle()
    let after = calls.prompts.count
    #expect(m.activity == .idle && m.problem == nil && m.unreadWords > 0 && m.unreadWords < 5400)
    m.catchUp(); await m.idle()
    #expect(m.unreadWords == 0 && calls.prompts.count > after && calls.prompts.count <= 8 && calls.most == 1)
  }

  @Test func failureIsQuietAndWaits() async throws {
    let m = model([], fail: true)
    m.write(first, .story); m.settle(beat: 0)
    #expect(await until { m.problem == "offline" })
    #expect(calls.prompts.count == 1 && m.memory == StoryMemory() && m.notice == nil)
  }

  @Test func writerDecides() async throws {
    let m = try await RenderTests.model(Drafts.station, Answers.station)
    let mira = m.memory.elements.first { $0.name == "Mira Sen" }!, mother = m.memory.elements.first { $0.name == "Aditya's mother" }!
    #expect(m.castForPanels().map(\.name) == ["Mira Sen"])
    m.add("He limps.", as: .look, to: m.memory.elements[0].id)
    #expect(m.castForPanels().count == 2)
    let guess = mira.entries.first { $0.standing == .inferred }!
    m.confirm(guess.id); #expect(m.memory.allEntries.first { $0.id == guess.id }.map { $0.isCanon && $0.standing == .inferred } == true)
    m.rename(mira.id, to: "Mrs Sen"); m.describe(mira.id, as: "Knows it all")
    let e = m.element(mira.id)!; #expect(e.name == "Mrs Sen" && e.nameIsWriters && e.shownLine == "Knows it all" && e.aliases.contains("Mira Sen"))
    m.merge(mother.id, into: mira.id)
    #expect(m.element(mother.id)?.mergedInto == mira.id && !m.memory.links.contains { $0.from == mother.id || $0.to == mother.id } && !m.cast.contains { $0.id == mother.id })
    m.putAside(mira.id); #expect(!m.cast.contains { $0.id == mira.id } && m.castForPanels().count == 1)
    m.restore(mira.id); #expect(m.cast.contains { $0.id == mira.id })
    m.dismiss(m.memory.clashes[0].id); await m.refresh(); #expect(m.liveClashes.count == 1)
  }

  @Test func agentsOnlySuggest() async throws {
    let m = try await RenderTests.model(Drafts.station, Answers.station)
    func suggest(_ p: [String: Any], _ who: String = "Codex") throws -> [String: Any] { try m.handle(method: "suggest_for_story", params: p, agent: who) }
    let story = try m.handle(method: "get_story", params: [:], agent: "Codex")
    #expect(JSONSerialization.isValidJSONObject(story) && (story["elements"] as? [Any])?.count == m.cast.count)
    let r = try suggest(["element": "Mira", "text": "She may be ill.", "standing": "inferred"], "you")
    let e = try #require(m.memory.allEntries.first { $0.id == r["entry_id"] as? String })
    #expect(e.author == "agent" && !e.isOwned && e.standing == .inferred)
    #expect((try suggest(["name": "The guard", "kind": "person", "text": "Who let her in?", "standing": "open"]))["new_element"] as? Bool == true)
    m.dismiss(e.id)
    for bad: [String: Any] in [["element": "Mira", "text": "She may be ill.", "standing": "inferred"], ["text": "x y", "standing": "established"], ["element": "Nobody", "text": "x y", "standing": "open"],
                               ["text": "x y z", "standing": "open", "quote": "not in it at all"], ["text": "", "standing": "open"], ["name": "Bo", "text": "x y", "standing": "open"]] {
      let was = m.memory
      #expect(throws: ATError.self) { try suggest(bad) }
      #expect(m.memory == was)
    }
  }

  @Test func damagedAndForeignFiles() throws {
    let file = folder.appendingPathComponent("story.json")
    try Data(#"{"elements":[{"id":"a","kind":"person","name":"Ana","entries":[{"id":"x","standing":"established","text":"t"},{"id":7}]},{"id":"b","kind":"dragon","name":"?"}],"threads":"oops"}"#.utf8).write(to: file)
    let s = StoryStore(folder: folder), m = s.load()
    #expect(m.elements.map(\.name) == ["Ana"] && m.elements[0].entries.map(\.standing) == [.inferred])
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("damaged") }.count == 1)
    var mine = m, theirs = m
    try s.save(m)
    theirs.elements[0].name = "Anna"; theirs.elements[0].nameIsWriters = true
    try JSONEncoder().encode(theirs).write(to: file)                     // sync, behind our back
    mine.elements[0].entries[0].call = .dismissed
    #expect(s.isStale)
    let both = try s.save(mine)
    #expect(both.elements[0].name == "Anna" && both.elements[0].entries[0].call == .dismissed && !s.isStale)
    try Data("garbage".utf8).write(to: file)
    #expect(StoryStore(folder: folder).load() == StoryMemory())
  }
}
