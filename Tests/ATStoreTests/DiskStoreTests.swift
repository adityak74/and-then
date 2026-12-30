import ATCore
import Foundation
import Testing
@testable import ATStore

#if os(Windows)
import WinSDK
/// Ends this process at once, with no chance to finish anything, as Task Manager does.
private func dieNow() { TerminateProcess(GetCurrentProcess(), 9) }
private let pace = 12.0      // a new process there takes longer to get as far as its first save
private let killed = ExitTest.Condition.exitCode(9)
#else
private func dieNow() { kill(getpid(), SIGKILL) }
private let pace = 1.0
private let killed = ExitTest.Condition.signal(SIGKILL)
#endif

/// A fresh folder, removed when the test is done with it.
final class Temp {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("at-test-\(UUID().uuidString)", isDirectory: true).resolvingSymlinksInPath()
  init() { try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
  deinit { try? FileManager.default.removeItem(at: url) }
  subscript(_ path: String) -> URL { url.appendingPathComponent(path) }
}
final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_800_000_000) }
func words(_ n: Int, _ w: String = "w") -> String { (0..<n).map { "\(w)\($0)" }.joined(separator: " ") }
func put(_ text: String, _ url: URL) throws {
  try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  try Data(text.utf8).write(to: url)
}
func get(_ url: URL) -> String? { (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } }

@Suite struct DiskStoreTests {
  let temp = Temp(), clock = Clock()
  var store: DiskStore { let c = clock; return DiskStore(library: temp["Library"], now: { c.now }) }

  @Test func roundTrip() throws {
    let s = store
    #expect(try s.projects().isEmpty)
    let a = try s.create(title: "Mara and the kettle", kind: .story, text: "Café 👩‍👩‍👧\r\nя")
    clock.now += 1
    let b = try s.create(title: "Roof", kind: .screenplay, text: "")
    #expect(try s.projects() == [b, a])
    #expect(try s.text(of: a.id) == "Café 👩‍👩‍👧\r\nя")
    #expect(FileManager.default.fileExists(atPath: temp["Library/\(b.id)/draft.fountain"].path))
    clock.now += 1
    try s.saveText("New", for: a.id)
    #expect(try s.projects().map(\.id) == [a.id, b.id])
    #expect(get(temp["Library/\(a.id)/draft.md"]) == "New")
    let panel = Panel(beatText: "x", style: .gouache, quote: "x", alt: "", mood: "#ffffff"), note = Note(author: "you", kind: .note, quote: "x", text: "y")
    try s.savePanels([panel], for: a.id); try s.saveNotes([note], for: a.id)
    #expect(try store.panels(of: a.id) == [panel])
    #expect(try store.notes(of: a.id) == [note])
    #expect(try s.panels(of: b.id).isEmpty && s.notes(of: b.id).isEmpty)
    // A stale copy of the metadata does not wind `modified` back.
    var stale = a; stale.finished = true
    try s.save(stale)
    #expect(try s.projects().first?.modified == clock.now && s.projects().first?.finished == true)
    #expect(Files.children(temp["Library/.tmp"]).isEmpty)
  }

  @Test func changingTheKindMovesTheDraft() throws {
    let s = store
    var p = try s.create(title: "A", kind: .story, text: "Text")
    p.kind = .screenplay
    try s.save(p)
    #expect(try s.text(of: p.id) == "Text")
    #expect(Files.children(temp["Library/\(p.id)"]) == ["draft.fountain", "project.json"])
  }

  @Test(arguments: ["../x", "a/b", "", ".trash", "..", "/etc"]) func badIDs(id: String) {
    #expect(throws: ATError.self) { try store.text(of: id) }
    #expect(throws: ATError.self) { try store.saveText("x", for: id) }
    #expect(throws: ATError.self) { try store.trash(id) }
    #expect(store.panelFolder(of: id).path.hasPrefix(temp["Library"].path + "/"))
  }

  @Test func snapshotsEveryFiveMinutes() throws {
    let s = store, p = try s.create(title: "A", kind: .story, text: "")
    try s.saveText("one", for: p.id)
    #expect(try s.snapshots(of: p.id).isEmpty)
    try s.saveText("one two", for: p.id)
    #expect(try s.snapshots(of: p.id).count == 1)
    clock.now += 299; try s.saveText("one two three", for: p.id)
    #expect(try s.snapshots(of: p.id).count == 1)
    clock.now += 2; try s.saveText("one two three four", for: p.id)
    clock.now += 600; try s.saveText("one two three four", for: p.id)       // unchanged
    let all = try s.snapshots(of: p.id)
    #expect(all.map(\.words) == [3, 1])
    #expect(try s.snapshotText(all[0], of: p.id) == "one two three")
    try s.takeSnapshot(of: p.id, reason: "Before / the ~ end: 終わり")
    #expect(try s.snapshots(of: p.id).first?.reason == "Before - the - end- 終わり")
    #expect(throws: ATError.self) { try s.snapshotText(Snapshot(id: "../../x", date: Date(), words: 0, reason: ""), of: p.id) }
  }

  @Test(arguments: [("English", words(60)), ("Japanese", String(repeating: "彼女は台所の窓を開けた。", count: 12)), ("Thai", String(repeating: "เธอเปิดหน้าต่างห้องครัว", count: 16)),
                    ("Arabic", String(repeating: "فتحت نافذة المطبخ الباردة، ", count: 15)), ("Hindi", String(repeating: "उसने रसोई की खिड़की खोली। ", count: 12))])
  func largeCuts(name: String, full: String) throws {
    let s = store, p = try s.create(title: name, kind: .story, text: full)
    #expect(Beats.words(full) >= 50)
    try s.saveText(full + "x", for: p.id)                                    // the regular one
    let before = try s.snapshots(of: p.id).count
    try s.saveText(String(full.prefix(full.count * 4 / 5)), for: p.id)
    #expect(try s.snapshots(of: p.id).count == before)
    try s.saveText(full, for: p.id)
    clock.now += 1
    try s.saveText(String(full.prefix(full.count / 2)), for: p.id)
    let last = try #require(try s.snapshots(of: p.id).first)
    #expect(try s.snapshotText(last, of: p.id) == full)
    #expect(last.words == Beats.words(full))
  }

  @Test func cutsThatHideFromWordCounts() throws {
    let s = store, p = try s.create(title: "A", kind: .story, text: words(100))
    try s.saveText(words(101), for: p.id); clock.now += 1
    // Pasted over with as many other words
    try s.saveText(words(100, "other"), for: p.id)
    #expect(try s.snapshotText(s.snapshots(of: p.id)[0], of: p.id) == words(101))
    // Held-down delete, a few words a save
    clock.now += 1; try s.saveText(words(120, "other"), for: p.id)
    for n in stride(from: 115, through: 5, by: -5) { clock.now += 0.3; try s.saveText(words(n, "other"), for: p.id) }
    let texts = try s.snapshots(of: p.id).map { try s.snapshotText($0, of: p.id) }
    #expect(texts.contains(words(120, "other")))
  }

  @Test func outsideChangesAreKept() throws {
    let s = store, p = try s.create(title: "A", kind: .story, text: "mine")
    try s.saveText("mine now", for: p.id); clock.now += 1
    try put("from another editor", temp["Library/\(p.id)/draft.md"])
    try s.saveText("mine again", for: p.id)
    #expect(try s.snapshotText(s.snapshots(of: p.id)[0], of: p.id) == "from another editor")
  }

  @Test func thinning() throws {
    let s = store, p = try s.create(title: "A", kind: .story, text: "")
    let start = clock.now
    for i in 0..<(20 * 24 * 2) { clock.now = start + Double(i) * 1800; try s.takeSnapshot(of: p.id, reason: "r\(i)") }
    let all = try s.snapshots(of: p.id), age = all.map { clock.now.timeIntervalSince($0.date) }
    #expect(age.filter { $0 <= 86_400 }.count == 49)
    #expect((140...150).contains(age.filter { $0 > 86_400 && $0 <= 7 * 86_400 }.count))
    let old = all.filter { clock.now.timeIntervalSince($0.date) > 7 * 86_400 }
    #expect((12...15).contains(old.count))
    #expect(Set(all.map { Calendar.current.startOfDay(for: $0.date) }).count >= 20)
  }

  @Test(arguments: ["", "{ not json", "[]", "\u{0}\u{0}"]) func damagedMetadata(json: String) throws {
    let p = try store.create(title: "Lost title", kind: .story, text: "\n# The kettle\n\nBody")
    try put(json, temp["Library/\(p.id)/project.json"])
    let found = try #require(try store.projects().first)
    #expect(found.id == p.id && found.title == "The kettle" && found.kind == .story)
    #expect(try store.text(of: p.id) == "\n# The kettle\n\nBody")
    try store.saveText("Body two", for: p.id)
    #expect(try JSONDecoder().decode(Project.self, from: Data(contentsOf: temp["Library/\(p.id)/project.json"])).title == "The kettle")
    #expect(Files.children(temp["Library/\(p.id)"]).contains { $0.hasPrefix("project.damaged-") } == !json.isEmpty)
  }

  @Test func missingAndHalfReadableFiles() throws {
    try put("INT. ROOF\n\nWind.", temp["Library/orphan/draft.fountain"])
    try put(#"{"title":"Kept","kind":"story","style":"from-a-newer-version","finished":true}"#, temp["Library/newer/project.json"])
    try put("x", temp["Library/newer/draft.md"])
    try FileManager.default.createDirectory(at: temp["Library/empty"], withIntermediateDirectories: true)
    let all = Dictionary(uniqueKeysWithValues: try store.projects().map { ($0.id, $0) })
    #expect(all.count == 2)
    #expect(all["orphan"]?.kind == .screenplay && all["orphan"]?.title == "INT. ROOF")
    #expect(all["newer"]?.title == "Kept" && all["newer"]?.finished == true)
    // One bad panel does not hide the others, and saving sets the damaged file aside.
    let good = Panel(beatText: "x", style: .gouache, quote: "", alt: "", mood: "#000000")
    let list = String(decoding: try Files.json([good]), as: UTF8.self).dropLast(2) + ",\n{\"id\":1}]"
    try put(String(list), temp["Library/newer/panels/panels.json"])
    #expect(try store.panels(of: "newer") == [good])
    try store.savePanels([good], for: "newer")
    #expect(Files.children(temp["Library/newer/panels"]).count == 2)
    // Old encodings open; a vanished draft comes back from its snapshot.
    try Data([0x43, 0x61, 0x66, 0xE9]).write(to: temp["Library/newer/draft.md"])
    #expect(try store.text(of: "newer") == "Café")
    try store.takeSnapshot(of: "newer", reason: "x")
    try FileManager.default.removeItem(at: temp["Library/newer/draft.md"])
    #expect(try store.text(of: "newer") == "Café")
  }

  @Test func trashKeepsEverything() throws {
    let s = store, p = try s.create(title: "A", kind: .story, text: "Text")
    try s.trash(p.id)
    #expect(try s.projects().isEmpty)
    #expect(get(temp["Library/.trash/\(p.id)/draft.md"]) == "Text")
    #expect(throws: ATError.self) { try s.saveText("late save", for: p.id) }
    #expect(throws: ATError.self) { try s.save(p) }
    _ = try s.create(p, text: "Second"); try s.trash(p.id)
    #expect(Files.children(temp["Library/.trash"]).count == 2)
    #expect(s.trashedIDs == [p.id])
  }

  @Test func puttingBack() throws {
    let s = store, p = try s.create(title: "A", kind: .screenplay, text: "One")
    try s.saveNotes([Note(author: "you", kind: .note, quote: "One", text: "n")], for: p.id); try s.takeSnapshot(of: p.id, reason: "kept")
    var done = p; done.finished = true; try s.save(done)
    try s.trash(p.id)
    let entry = try #require(s.trashed().first); #expect(s.trashed().count == 1 && entry.project.title == "A" && entry.words == 1)
    #expect(try s.putBack(entry.entry).id == p.id)
    #expect(try s.text(of: p.id) == "One" && s.notes(of: p.id).count == 1 && s.snapshots(of: p.id).count == 1 && s.projects().first?.finished == true)
    #expect(s.trashed().isEmpty && s.trashedIDs.isEmpty)
    try s.saveText("One two", for: p.id)
    // Trashed twice: both come back, neither over the other
    try s.trash(p.id); _ = try s.create(p, text: "Second"); try s.trash(p.id)
    #expect(s.trashed().count == 2)
    for t in s.trashed() { try s.putBack(t.entry) }
    #expect(try Set(s.projects().map { try s.text(of: $0.id) }) == ["One two", "Second"] && s.trashedIDs.isEmpty)
    // Scraps left in its place do not stop it, and nothing outside the trash can be named
    try s.trash(p.id); try put("png", temp["Library/\(p.id)/panels/late.png"]); #expect(s.trashedIDs == [p.id])
    #expect(try s.putBack(s.trashed()[0].entry).id == p.id)
    for bad in ["../x", "", "nothing", ".trash"] { #expect(throws: ATError.self) { try s.putBack(bad) } }
  }

  /// A child process saves without pause and is killed at an arbitrary moment. The draft must be one whole save.
  @Test(arguments: [40, 95, 170]) func killedWhileSaving(ms: Int) async throws {
    let library = temp["Library"].path
    let p = try store.create(title: "A", kind: .story, text: "start")
    await #expect(processExitsWith: killed) { [library = library as String, id = p.id as String, ms = ms as Int] in
      let s = DiskStore(library: URL(fileURLWithPath: library))
      _ = CrashGuard(root: URL(fileURLWithPath: library)).begin()
      Thread.detachNewThread { Thread.sleep(forTimeInterval: Double(ms) / 1000 * pace); dieNow() }
      var i = 0
      while true { i += 1; try s.saveText("begin \(i) " + String(repeating: "\(i) ", count: 20_000) + "end \(i)", for: id) }
    }
    let text = try store.text(of: p.id), parts = text.split(separator: " ")
    #expect(parts.count == 20_004 && parts.first == "begin" && Set(parts.dropFirst().filter { $0 != "end" }).count == 1, "\(parts.count) words from “\(text.prefix(20))” to “\(text.suffix(20))”")
    #expect(try store.projects().map(\.title) == ["A"])
    #expect(CrashGuard(root: temp["Library"]).begin())
  }

  #if os(Windows)
  let sleeper = (URL(fileURLWithPath: "C:/Windows/System32/PING.EXE"), ["-n", "20", "127.0.0.1"])
  #else
  let sleeper = (URL(fileURLWithPath: "/bin/sleep"), ["20"])
  #endif
  @Test func crashGuard() throws {
    let a = CrashGuard(root: temp.url)
    #expect(!a.begin()); a.end()
    #expect(!a.begin())
    #expect(CrashGuard(root: temp.url).begin())                               // a never said goodbye
    // Another copy that is still running is not a crash, and keeps its marker.
    let other = try Process.run(sleeper.0, arguments: sleeper.1)
    defer { other.terminate() }
    try put(CrashGuard.identity(CrashGuard.PID(other.processIdentifier))!, temp["running"])
    let b = CrashGuard(root: temp.url)
    #expect(!b.begin()); b.end()
    #expect(get(temp["running"]) != nil)
  }

  @Test func keychain() throws {
    let k = Keychain(service: "And Then TEST \(UUID().uuidString)")
    defer { try? k.delete("a") }
    #expect(try k.get("a") == nil)
    try k.set("één", for: "a"); try k.set("two", for: "a")
    #expect(try k.get("a") == "two")
    try k.delete("a"); try k.delete("a")
    #expect(try k.get("a") == nil)
  }
}
