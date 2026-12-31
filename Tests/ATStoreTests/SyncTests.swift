import ATCore
import Foundation
import Testing
@testable import ATStore

/// A remote whose versions are not hashes, and which can fail or offer hostile paths.
final class FakeRemote: RemoteStore, @unchecked Sendable {
  let name: String
  var files: [String: (data: Data, version: Int)] = [:], writes: [String] = [], reads: [String] = [], failing: Set<String> = [], count = 0
  var onRead: (String) -> Void = { _ in }
  init(_ name: String = "fake") { self.name = name }
  func list() async throws -> [String: String] { files.mapValues { "v\($0.version)" } }
  func read(_ path: String) async throws -> Data {
    reads.append(path); onRead(path)
    if failing.contains(path) { throw ATError("offline") }
    return files[path]!.data
  }
  func write(_ path: String, _ data: Data) async throws {
    if failing.contains(path) { throw ATError("offline") }
    count += 1; writes.append(path); files[path] = (data, count)
  }
}

@Suite struct SyncTests {
  let temp = Temp()
  struct Device { var store: DiskStore, engine: SyncEngine }
  func device(_ name: String, _ remote: RemoteStore) -> Device {
    let library = temp["\(name)/Library"]
    return Device(store: DiskStore(library: library), engine: SyncEngine(library: library, remote: remote, stateFile: temp["\(name)/sync.json"]))
  }
  var cloud: FolderRemote { FolderRemote(folder: temp["Cloud"]) }

  @Test(arguments: [true, false]) func twoDevices(folder: Bool) async throws {
    let remote: RemoteStore = folder ? cloud : FakeRemote()
    let a = device("A", remote), b = device("B", remote)
    let p = try a.store.create(title: "Kettle", kind: .story, text: "one")
    try put("png", a.store.panelFolder(of: p.id).appendingPathComponent("art.png"))
    try a.store.takeSnapshot(of: p.id, reason: "private")
    #expect(try await a.engine.sync().pushed == 3)
    let first = try await b.engine.sync()
    #expect(first.pulled == [p.id] && first.pushed == 0 && first.conflicts.isEmpty)
    #expect(try b.store.projects() == a.store.projects())
    #expect(get(b.store.panelFolder(of: p.id).appendingPathComponent("art.png")) == "png")
    #expect(try b.store.snapshots(of: p.id).isEmpty)
    // Quiet when nothing changed
    for d in [a, b, a] { let r = try await d.engine.sync(); #expect(r.pushed == 0 && r.pulled.isEmpty && r.conflicts.isEmpty) }
    // An edit travels, and the text it replaces is kept
    try b.store.saveText("one two", for: p.id)
    _ = try await b.engine.sync()
    #expect(try await a.engine.sync().pulled == [p.id])
    #expect(try a.store.text(of: p.id) == "one two")
    #expect(try a.store.snapshots(of: p.id).map { try a.store.snapshotText($0, of: p.id) } == ["one"])   // already held, so not kept twice
    try a.store.saveText("one two three", for: p.id)
    _ = try await a.engine.sync(); _ = try await b.engine.sync()
    let kept = try #require(try b.store.snapshots(of: p.id).first { $0.reason == "Before sync" })
    #expect(try b.store.snapshotText(kept, of: p.id) == "one two")
  }

  @Test(arguments: [true, false]) func voiceNotesTravelAndCanBeTakenBack(folder: Bool) async throws {
    let remote: RemoteStore = folder ? cloud : FakeRemote()
    let a = device("A", remote), b = device("B", remote), p = try a.store.create(title: "Kettle", kind: .story, text: "one")
    try put("sound", a.store.voiceFolder(of: p.id).appendingPathComponent("v1.m4a")); try put("tape", a.store.voiceFolder(of: p.id).appendingPathComponent("v2.caf"))
    try a.store.saveVoices([VoiceNote(id: "v1", quote: "one", text: "Said.", tags: ["plot"], seconds: 2)], for: p.id)
    #expect(try await a.engine.sync().pushed == 4); _ = try await b.engine.sync()        // the tape of a recording in progress stays here
    #expect(try b.store.voices(of: p.id) == a.store.voices(of: p.id)); #expect(get(b.store.voiceFolder(of: p.id).appendingPathComponent("v1.m4a")) == "sound")
    // One adds a note while the other removes the first: both hold.
    try a.store.saveVoices(a.store.voices(of: p.id) + [VoiceNote(id: "v3", text: "More.")], for: p.id)
    var l = try b.store.voices(of: p.id); l[0].status = .dismissed; try b.store.saveVoices(l, for: p.id); try put("", b.store.voiceFolder(of: p.id).appendingPathComponent("v1.m4a"))
    _ = try await b.engine.sync(); _ = try await a.engine.sync(); _ = try await b.engine.sync()
    for d in [a, b] { #expect(try d.store.voices(of: p.id).map(\.status) == [.dismissed, .open]); #expect(get(d.store.voiceFolder(of: p.id).appendingPathComponent("v1.m4a")) == "") }
  }

  @Test func bothChanged() async throws {
    let a = device("A", cloud), b = device("B", cloud)
    let p = try a.store.create(title: "Kettle", kind: .story, text: "start")
    _ = try await a.engine.sync(); _ = try await b.engine.sync()
    try a.store.saveText("from A", for: p.id); try b.store.saveText("from B", for: p.id)
    _ = try await a.engine.sync()
    let r = try await b.engine.sync()
    #expect(r.conflicts.count == 1)
    #expect(try b.store.text(of: p.id) == "from B")
    let copy = try #require(try b.store.projects().first { $0.id != p.id })
    #expect(copy.title == "Kettle (from another device)" && r.conflicts == ["\(copy.id)/draft.md"])
    #expect(try b.store.text(of: copy.id) == "from A")
    // Everyone ends up with both, once
    #expect(try await a.engine.sync().conflicts.isEmpty)
    #expect(try await b.engine.sync().conflicts.isEmpty)
    for d in [a, b] { #expect(try Set(d.store.projects().map { try d.store.text(of: $0.id) }) == ["from A", "from B"]) }
    #expect(try a.store.projects().count == 2)
  }

  @Test func sameEditOnBothIsNoConflict() async throws {
    let a = device("A", cloud), b = device("B", cloud)
    let p = try a.store.create(title: "K", kind: .story, text: "start")
    _ = try await a.engine.sync(); _ = try await b.engine.sync()
    for d in [a, b] { try d.store.saveText("same", for: p.id) }
    _ = try await a.engine.sync()
    #expect(try await b.engine.sync().conflicts.isEmpty)
  }

  @Test func metadataAndNotesMerge() async throws {
    let a = device("A", cloud), b = device("B", cloud)
    var p = try a.store.create(title: "K", kind: .story, text: "x")
    let shared = Note(author: "you", kind: .note, quote: "x", text: "shared")
    try a.store.saveNotes([shared], for: p.id)
    _ = try await a.engine.sync(); _ = try await b.engine.sync()
    let mine = Note(author: "you", kind: .note, quote: "x", text: "A"), theirs = Note(author: "Codex", kind: .note, quote: "x", text: "B")
    var done = shared; done.status = .dismissed
    try a.store.saveNotes([done, mine], for: p.id); try b.store.saveNotes([shared, theirs], for: p.id)
    p.title = "Renamed on A"; try a.store.save(p)
    var q = try b.store.projects()[0]; q.finished = true; try b.store.save(q)
    _ = try await a.engine.sync()
    #expect(try await b.engine.sync().conflicts.isEmpty)
    _ = try await a.engine.sync()
    for d in [a, b] {
      #expect(try d.store.projects()[0].title == "Renamed on A" && d.store.projects()[0].finished)
      #expect(try Set(d.store.notes(of: p.id).map(\.text)) == ["shared", "A", "B"])
      #expect(try d.store.notes(of: p.id)[0].status == .dismissed)
    }
    // The same field changed twice: ours stays, theirs is set aside and reported
    var x = try a.store.projects()[0], y = x
    x.title = "AA"; y.title = "BB"
    try a.store.save(x); try b.store.save(y)
    _ = try await a.engine.sync()
    let r = try await b.engine.sync()
    #expect(try b.store.projects()[0].title == "BB" && r.conflicts.count == 1)
    #expect(try get(b.store.library.appendingPathComponent(#require(r.conflicts.first)))?.contains("AA") == true)
  }

  @Test func missingFilesAreCopiedNotDeleted() async throws {
    let a = device("A", cloud), p = try a.store.create(title: "K", kind: .story, text: "x")
    _ = try await a.engine.sync()
    let here = temp["A/Library/\(p.id)/draft.md"], there = temp["Cloud/\(p.id)/draft.md"]
    try FileManager.default.removeItem(at: here); _ = try await a.engine.sync()
    #expect(get(here) == "x")
    try FileManager.default.removeItem(at: there); _ = try await a.engine.sync()
    #expect(get(there) == "x")
  }

  @Test func trashStaysTrash() async throws {
    let a = device("A", cloud), p = try a.store.create(title: "K", kind: .story, text: "x")
    _ = try await a.engine.sync()
    try a.store.trash(p.id)
    let r = try await a.engine.sync()
    #expect(r.pulled.isEmpty && r.pushed == 0)
    #expect(try a.store.projects().isEmpty)
    #expect(get(temp["Cloud/\(p.id)/draft.md"]) == "x")
  }

  @Test func puttingBackBringsWhatHappenedMeanwhile() async throws {
    let a = device("A", cloud), b = device("B", cloud), p = try a.store.create(title: "K", kind: .story, text: "one")
    _ = try await a.engine.sync(); _ = try await b.engine.sync()
    try a.store.saveText("one, and words nobody else has", for: p.id); try a.store.trash(p.id)
    try b.store.saveText("one two", for: p.id); _ = try await b.engine.sync()
    let quiet = try await a.engine.sync(); #expect(quiet.pulled.isEmpty && quiet.pushed == 0)
    #expect(try b.store.projects().count == 1)
    try a.store.putBack(a.store.trashed()[0].entry)
    _ = try await a.engine.sync(); _ = try await b.engine.sync()
    for d in [a, b] { #expect(try Set(d.store.projects().map { try d.store.text(of: $0.id) }) == ["one, and words nobody else has", "one two"]) }
  }

  @Test func kindChangeTravels() async throws {
    let a = device("A", cloud), b = device("B", cloud)
    var p = try a.store.create(title: "K", kind: .story, text: "x")
    _ = try await a.engine.sync(); _ = try await b.engine.sync()
    p.kind = .screenplay; try a.store.save(p)
    try a.store.saveText("INT. ROOF", for: p.id)
    for d in [a, b, a] { #expect(try await d.engine.sync().conflicts.isEmpty) }
    #expect(!FileManager.default.fileExists(atPath: temp["A/Library/\(p.id)/draft.md"].path))
    #expect(try b.store.projects().map(\.kind) == [.screenplay])
    #expect(try b.store.text(of: p.id) == "INT. ROOF")
  }

  @Test func hostilePaths() async throws {
    let remote = FakeRemote(), a = device("A", remote), p = try a.store.create(title: "K", kind: .story, text: "x")
    for path in ["../evil/draft.md", "/etc/draft.md", "x/../../draft.md", "x/../y/draft.md", ".trash/x/draft.md", ".trash/draft.md", "x/panels/../../../a.png", "x/panels/run.sh", "x//draft.md", "x/.git/draft.md",
                 "x/snapshots/1~1~a.md", "draft.md", "Readable/draft.md", "x/panels/sub/a.png", "x\\..\\y/draft.md", "\(p.id.uppercased())/draft.md"] {
      remote.files[path] = (Data("evil".utf8), 0)
    }
    let r = try await a.engine.sync()
    #expect(r.pulled.isEmpty && remote.reads.isEmpty)
    #expect(try a.store.projects().map(\.id) == [p.id])
    #expect(Files.children(temp.url) == ["A"])
  }

  @Test func symlinksAreNotFollowed() async throws {
    let fm = FileManager.default, secret = temp["secret"]
    try put("secret", secret.appendingPathComponent("draft.md"))
    try fm.createDirectory(at: temp["Cloud"], withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: temp["Cloud/linked"], withDestinationURL: secret)
    try put("{}", temp["Cloud/half/project.json"])
    try fm.createSymbolicLink(at: temp["Cloud/half/draft.md"], withDestinationURL: secret.appendingPathComponent("draft.md"))
    #expect(try await cloud.list().keys.sorted() == ["half/project.json"])
    for path in ["linked/draft.md", "half/draft.md", "../secret/draft.md", "/etc/hosts", "a/../../secret/draft.md", ""] {
      await #expect(throws: ATError.self) { try await cloud.read(path) }
      await #expect(throws: ATError.self) { try await cloud.write(path, Data("x".utf8)) }
    }
    #expect(get(secret.appendingPathComponent("draft.md")) == "secret")
    // A link inside the library is not written through either
    let remote = FakeRemote(), a = device("A", remote)
    try fm.createDirectory(at: a.store.library, withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: a.store.library.appendingPathComponent("out"), withDestinationURL: secret)
    remote.files["out/draft.md"] = (Data("evil".utf8), 1)
    await #expect(throws: ATError.self) { try await a.engine.sync() }
    #expect(get(secret.appendingPathComponent("draft.md")) == "secret")
  }

  @Test func damagedFilesDoNotSpread() async throws {
    let remote = FakeRemote(), a = device("A", remote), p = try a.store.create(title: "Good", kind: .story, text: "x")
    _ = try await a.engine.sync()
    let file = temp["A/Library/\(p.id)/project.json"]
    try put("{ broken", file)
    #expect(try await a.engine.sync().pulled == [p.id])
    #expect(try a.store.projects()[0].title == "Good")
    remote.files["\(p.id)/project.json"] = (Data("<html>".utf8), 99)
    #expect(try await a.engine.sync().pushed == 1)
    #expect(try JSONDecoder().decode(Project.self, from: remote.files["\(p.id)/project.json"]!.data).title == "Good")
  }

  @Test func writingWhileSyncing() async throws {
    let remote = FakeRemote(), a = device("A", remote), p = try a.store.create(title: "K", kind: .story, text: "x")
    _ = try await a.engine.sync()
    remote.files["\(p.id)/draft.md"] = (Data("remote".utf8), 50)
    remote.onRead = { _ in try? a.store.saveText("typed just now", for: p.id) }
    _ = try await a.engine.sync()
    #expect(try a.store.text(of: p.id) == "typed just now")
    remote.onRead = { _ in }
    #expect(try await a.engine.sync().conflicts.count == 1)                  // now settled as a conflict, with both texts kept
    #expect(try Set(a.store.projects().map { try a.store.text(of: $0.id) }) == ["typed just now", "remote"])
  }

  @Test func oneFailureDoesNotStopTheRest() async throws {
    let remote = FakeRemote(), a = device("A", remote)
    let p = try a.store.create(title: "One", kind: .story, text: "x")
    _ = try await a.engine.sync()
    remote.files["new/draft.md"] = (Data("hello".utf8), 70)
    remote.files["\(p.id)/draft.md"] = (Data("y".utf8), 71); remote.failing = ["\(p.id)/draft.md"]
    await #expect(throws: ATError.self) { try await a.engine.sync() }
    #expect(try a.store.text(of: "new") == "hello")
    remote.failing = []
    #expect(try await Set(a.engine.sync().pulled) == ["new", p.id])          // includes what the failed run pulled
  }

  @Test func anotherRemoteStartsFresh() async throws {
    let old = FakeRemote("one"), a = device("A", old), p = try a.store.create(title: "K", kind: .story, text: "newest")
    _ = try await a.engine.sync()
    let other = FakeRemote("two")
    other.files["\(p.id)/draft.md"] = (Data("ancient".utf8), 1)
    let r = try await device("A", other).engine.sync()
    #expect(r.conflicts.count == 1)
    #expect(try a.store.text(of: p.id) == "newest")
  }

  @Test func overlappingCallsShareOneRun() async throws {
    let remote = FakeRemote(), a = device("A", remote)
    _ = try a.store.create(title: "K", kind: .story, text: "x")
    async let one = a.engine.sync(), two = a.engine.sync()
    _ = try await (one, two)
    #expect(remote.writes.count == Set(remote.writes).count)
  }

  @Test func readableCopies() async throws {
    let a = device("A", cloud)
    _ = try a.store.create(title: "../../Mara: a/b?", kind: .story, text: "m")
    let p = try a.store.create(title: "Same", kind: .screenplay, text: "1"), q = try a.store.create(title: "same", kind: .screenplay, text: "2")
    _ = try a.store.create(title: "やかん", kind: .story, text: "湯"); _ = try a.store.create(title: "Blank", kind: .story, text: " \n")
    _ = try await a.engine.sync()
    #expect(Set(Files.children(temp["Cloud/Readable"])) == ["-..-Mara- a-b-.md", "Same.fountain", "same (\(q.id.prefix(8))).fountain", "やかん.md"])
    #expect(!Files.children(temp.url).contains("Mara"))
    try put("edited by hand", temp["Cloud/Readable/Same.fountain"])
    let r = try await a.engine.sync()
    #expect(r.pulled.isEmpty)
    #expect(try a.store.text(of: p.id) == "1")
  }

  @Test func folders() async throws {
    await #expect(throws: ATError.self) { try await FolderRemote(folder: temp["Unplugged/And Then"]).list() }
    #if os(Windows)      // each system keeps its cloud folders in places of its own
    for f in ["My Drive", "Dropbox", "OneDrive"] { try FileManager.default.createDirectory(at: temp[f], withIntermediateDirectories: true) }
    let s = FolderRemote.suggestions(home: temp.url)
    try #require(s.map(\.label) == ["Google Drive", "OneDrive", "Dropbox"])
    #expect(s[0].url.path.hasSuffix("My Drive/And Then"))
    #else
    for f in ["Library/CloudStorage/GoogleDrive-me@example.com/My Drive", "Library/CloudStorage/Dropbox", "Dropbox"] { try FileManager.default.createDirectory(at: temp[f], withIntermediateDirectories: true) }
    let s = FolderRemote.suggestions(home: temp.url)
    #expect(s.map(\.label) == ["Dropbox", "Google Drive (me@example.com)"])
    #expect(s[1].url.path.hasSuffix("My Drive/And Then"))
    #endif
  }
}
