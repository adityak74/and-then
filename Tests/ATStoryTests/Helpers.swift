import ATCore
import Foundation
@testable import ATStory

/// Story models for tests, on every system.
enum Made {
  @MainActor static func model(_ d: TestDraft, _ answers: [String], change: (inout StoryMemory) -> Void = { _ in }) async throws -> StoryModel {
    let said = Said(answers)
    var m = try await Replay.run(d, advise: true) { _, _, _, _ in said.next() }.memory
    change(&m)
    let model = try idleModel(d); model.set(m); model.write(d.parts.joined(separator: "\n\n"), d.kind)
    await model.refresh()
    return model
  }
  @MainActor static func idleModel(_ d: TestDraft) throws -> StoryModel {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("story-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return StoryModel(folder: dir, project: Project(title: d.title, kind: d.kind), reader: StoryReader { _, _, _, _ in throw ATError("offline") }, pace: 0.01)
  }
}
extension StoryModel { func write(_ text: String, _ kind: WorkKind) { let s = Beats.split(text, kind: kind); textChanged(text, chapters: s.chapters, beats: s.beats) } }
/// Answers in the order they were given.
final class Said: @unchecked Sendable {
  private var left: [String]; private let lock = NSLock()
  init(_ a: [String]) { left = a }
  func next() -> Data { lock.withLock { left.isEmpty ? Data("{}".utf8) : Data(left.removeFirst().utf8) } }
}

enum Replay {
  struct Recorded: Codable { var draft: String, answers: [String], advice: String? }
  /// Writes the draft part by part and folds in each answer, as the app does.
  static func run(_ d: TestDraft, whole: Bool = false, advise: Bool = false, ask: @escaping StoryReader.Ask) async throws -> (memory: StoryMemory, recorded: Recorded) {
    final class Box: @unchecked Sendable { var said: [String] = [] }
    let box = Box(), now = Date(timeIntervalSinceReferenceDate: 0)
    let reader = StoryReader { s, p, j, t in let a = try await ask(s, p, j, t); box.said.append(String(decoding: a, as: UTF8.self)); return a }
    var m = StoryMemory(), draft = StoryDraft("", kind: d.kind)
    for i in (whole ? d.parts.count - 1 : 0)..<d.parts.count {
      draft = StoryDraft(d.parts[...i].joined(separator: "\n\n"), kind: d.kind)
      m = StoryMerge.recheck(m, draft: draft)
      let batch = StoryReader.batch(draft.unread(m.read), size: StoryReader.catchUpSize)
      let got = try await reader.read(batch, draft: draft, memory: m, title: d.title, kind: d.kind)
      let near = batch.dropFirst().reduce(batch[0].range) { NSUnionRange($0, $1.range) }
      m = StoryMerge.apply(got.change, refs: got.refs, to: m, draft: draft, near: near, now: now.addingTimeInterval(Double(i))).memory
      for p in batch { for k in p.marks { m.read[k] = String(p.chapter) } }
    }
    let answers = box.said
    if advise { m = StoryMerge.advise(try await reader.advise(draft: draft, memory: m, title: d.title, kind: d.kind), to: m, draft: draft, author: "claude", now: now.addingTimeInterval(100)) }
    return (m, .init(draft: d.name, answers: answers, advice: advise ? box.said.last : nil))
  }

  static func describe(_ m: StoryMemory) -> String {
    let name = Dictionary(m.elements.map { ($0.id, $0.name) }) { a, _ in a }
    func say(_ e: StoryEntry) -> String { "[\(e.standing)\(e.isLook ? ", look" : "")\(e.answers != nil ? ", answer" : "")] \(e.text)\(e.quote.isEmpty ? "" : " «\(e.quote)»")" }
    var s = ""
    for e in m.elements { s += "\n\(e.kind) \(e.name) (\(e.aliases.joined(separator: ", "))): \(e.line)\n" + e.entries.map { "   \(say($0))\n" }.joined() }
    s += "\nLINKS\n" + m.links.map { "   \(name[$0.from] ?? "?") - \(name[$0.to] ?? "?"): \(say($0.entry))\n" }.joined()
    s += "\nEVENTS\n" + m.events.map { "   (\($0.when)) \(say($0.entry)) \($0.who.compactMap { name[$0] })\n" }.joined()
    s += "\nTHREADS\n" + m.threads.map { "   \(say($0))\n" }.joined()
    return s + "\nCLASHES\n" + m.clashes.map { "   \($0.text) «\($0.first)» «\($0.second)»\n" }.joined()
  }
}
