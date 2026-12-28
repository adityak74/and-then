import ATCore
import Foundation
import Testing
@testable import ATStore

@Suite struct StorySyncTests {
  let temp = Temp()
  func write(_ m: StoryMemory, _ s: DiskStore, _ id: String) throws { try Files.json(m).write(to: s.library.appendingPathComponent("\(id)/story.json"), options: .atomic) }
  func read(_ s: DiskStore, _ id: String) throws -> StoryMemory { try #require(StoryMemory.read(Data(contentsOf: s.library.appendingPathComponent("\(id)/story.json")))).memory }

  /// Two devices, each with its own decisions; none may be lost.
  @Test func decisionsFromBothDevicesStay() async throws {
    let cloud = FolderRemote(folder: temp["Cloud"])
    func device(_ n: String) -> (DiskStore, SyncEngine) { let l = temp["\(n)/Library"]; return (DiskStore(library: l), SyncEngine(library: l, remote: cloud, stateFile: temp["\(n)/sync.json"])) }
    let (a, ea) = device("A"), (b, eb) = device("B"), id = try a.create(title: "K", kind: .story, text: "x").id
    var m = StoryMemory()
    let entries = (0..<4).map { StoryEntry(id: "g\($0)", standing: .inferred, text: "guess \($0)") }
    m.elements = [StoryElement(id: "mira", kind: .person, name: "Unknown woman", entries: entries), StoryElement(id: "w", kind: .person, name: "Woman"), StoryElement(id: "leela", kind: .person, name: "Leela", call: .dismissed)]
    m.links = [StoryLink(id: "l", from: "w", to: "leela", entry: StoryEntry(id: "l", standing: .inferred, text: "sisters"))]
    try write(m, a, id)
    _ = try await ea.sync(); _ = try await eb.sync()
    #expect(try read(b, id) == m)

    var x = m, y = m
    x.elements[0].entries[0].call = .confirmed; x.elements[0].name = "Mira"; x.elements[0].nameIsWriters = true
    x.absorb("w", into: "mira"); x.read = ["p1": "0"]
    x.elements[2].call = .confirmed                                    // brought back on A
    y.elements[0].entries[1].call = .dismissed; y.elements[0].call = .confirmed; y.read = ["p2": "0"]
    y.elements[1].entries.append(StoryEntry(id: "new", standing: .established, text: "She waits", quote: "x"))
    y.elements[0].entries.append(StoryEntry(id: "own", standing: .inferred, text: "Mine", call: .confirmed, author: "you"))
    try write(x, a, id); try write(y, b, id)
    _ = try await ea.sync()
    #expect(try await eb.sync().conflicts.isEmpty)
    _ = try await ea.sync()
    let r = try read(a, id), mira = r.elements[0]
    #expect(try r == read(b, id))
    #expect(mira.name == "Mira" && mira.call == .confirmed && r.elements[1].mergedInto == "mira" && r.elements[2].call == .confirmed)
    #expect(mira.entries.first { $0.id == "g0" }?.call == .confirmed && mira.entries.first { $0.id == "g1" }?.call == .dismissed)
    #expect(Set(mira.entries.map(\.id)) == ["g0", "g1", "g2", "g3", "new", "own"] && r.links[0].from == "mira" && Set(r.read.keys) == ["p1", "p2"])

    // Decided differently on both: ours stays, theirs is set aside and reported
    var p = r, q = r
    p.elements[0].entries[p.elements[0].entries.firstIndex { $0.id == "g2" }!].call = .confirmed
    q.elements[0].entries[q.elements[0].entries.firstIndex { $0.id == "g2" }!].call = .dismissed
    try write(p, a, id); try write(q, b, id)
    _ = try await ea.sync()
    #expect(try await eb.sync().conflicts.count == 1)
    // A damaged file is never sent out
    try Data("{broken".utf8).write(to: a.library.appendingPathComponent("\(id)/story.json"))
    _ = try await ea.sync()
    #expect(try read(a, id) == read(b, id))
  }
}
