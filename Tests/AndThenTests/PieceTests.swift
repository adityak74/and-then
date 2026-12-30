import ATCore
import Foundation
import Testing
@testable import AndThen

/// The whole model with a library of its own in a temporary folder. The person's library and settings are never opened.
@MainActor @Suite(.serialized) struct PieceTests {
  let home: URL, m: AppModel
  init() throws {
    home = FileManager.default.temporaryDirectory.appendingPathComponent("and-then-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    setenv("ANDTHEN_HOME", home.path, 0)      // settings of their own, whichever suite says it first
    try #require(Prefs.isTest)
    m = AppModel(library: home.appendingPathComponent("Library", isDirectory: true)); m.prefs.step = .done; m.prefs.chosenPaper = true; m.prefs.autoDraw = false; m.prefs.readAlong = false; m.screen = .drawer
  }
  private func done() { m.leave(); m.prefs.store.dictionaryRepresentation().keys.forEach(m.prefs.store.removeObject); try? FileManager.default.removeItem(at: home) }
  private func type(_ s: String) { m.editor.view.setSelectedRange(NSRange(location: m.editor.length, length: 0)); m.editor.view.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
  private func texts() throws -> Set<String> { try Set(m.store.projects().map { try m.store.text(of: $0.id) }) }

  @Test func renamingAndFinishingKeepWordsNotYetSaved() throws {
    defer { done() }
    let id = try m.store.create(title: "One", kind: .story, text: "Begun.").id; m.open(id)
    type(" More."); m.rename("  Two\nlines "); type(" And more."); m.change(id) { $0.finished = true }; m.flush()
    let p = try #require(m.store.projects().first)
    #expect(p.title == "Two lines" && p.finished)
    #expect(try m.store.text(of: id) == "Begun. More. And more.")
    #expect(m.project?.title == p.title && m.project?.finished == true)
    m.rename("   "); #expect(m.project?.title == "Two lines")
  }
  @Test func theEndPutsTheMarksAwayAndKeepsThem() throws {
    defer { done() }
    let id = try m.store.create(title: WorkKind.story.untitled, kind: .story, text: "Begun. Over.").id; m.open(id)
    m.addNote(Note(author: "you", kind: .note, quote: "Over.", text: "Is it?")); m.marks()
    #expect(m.editor.view.marks.count == 1 && m.untitled)
    type(" Now."); m.finish(id, true)
    #expect(m.editor.view.marks.isEmpty && m.openNotes.count == 1)
    m.flush()
    let p = try #require(m.store.projects().first); #expect(p.finished && p.ended != nil)
    #expect(try m.store.text(of: id) == "Begun. Over. Now.")
    m.rename("The Hook"); #expect(!m.untitled && m.project?.finished == true && m.project?.ended == p.ended)
    m.finish(id, false)
    #expect(try m.editor.view.marks.count == 1 && m.project?.finished == false && m.store.projects().first?.ended == nil)
  }
  @Test func everyPieceKeepsItsOwnPage() throws {
    defer { done() }
    let old = Project(title: "Old", kind: .story, created: m.prefs.papersSince.addingTimeInterval(-60)); #expect(m.paper(of: old) == m.prefs.paperBefore)
    m.dress(.office)
    let a = try m.store.create(title: "A", kind: .story, text: "One.").id, b = try m.store.create(title: "B", kind: .story, text: "Two.").id
    m.open(a); m.open(b); m.choose(.exercisebook)
    #expect(m.project?.paper == Paper.exercisebook.rawValue)
    m.open(a); #expect(m.prefs.paper == .office && m.palette.paper == .office)
    m.open(b); #expect(m.prefs.paper == .exercisebook && m.editor.text == "Two.")
    m.open(a); m.showDrawer(); m.choose(.typewriter)      // from the library: for the next piece, not for these
    #expect(try m.store.projects().allSatisfy { $0.paper != Paper.typewriter.rawValue })
  }
  @Test func anEmptyPageIsUsedAgain() throws {
    defer { done() }
    m.begin(.story); let first = try #require(m.project?.id); m.showDrawer()
    m.begin(.story); #expect(m.project?.id == first); m.showDrawer()
    m.begin(.article); #expect(try m.project?.id != first && m.store.projects().count == 2); m.showDrawer()
    m.begin(.story); type("Words."); m.showDrawer()
    m.begin(.story); let second = try #require(m.project?.id); #expect(second != first)
    // Emptied, but once written on: its history may hold the only copy, so it is not used again.
    type("Gone."); m.flush(); try m.store.takeSnapshot(of: second, reason: "Test")
    m.editor.view.selectAll(nil); m.editor.view.insertText("", replacementRange: m.editor.view.selectedRange()); m.showDrawer()
    m.begin(.story); #expect(m.project?.id != second && m.project?.id != first)
    #expect(try m.store.text(of: first) == "Words.")
  }
  @Test func aNoteIsPencilUntilItIsOpened() throws {
    defer { done() }
    let id = try m.store.create(title: "One", kind: .story, text: "Begun. Over.").id; m.open(id)
    let n = Note(author: "claude", kind: .note, quote: "Over.", text: "Is it?"); m.addNote(n); m.marks()
    #expect(m.editor.view.marks.map(\.style) == [.pencil])
    m.openNote = n.id; #expect(m.editor.view.marks.map(\.style) == [.underline])
    m.openNote = nil; #expect(m.editor.view.marks.map(\.style) == [.pencil])
  }
  @Test func saysWhenItWasBegunAndFinished() {
    var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
    let l = Locale(identifier: "en_GB"), day = { (y: Int, m: Int, d: Int) in c.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    #expect(Say.span(day(2026, 6, 3), day(2026, 12, 29), calendar: c, locale: l) == "Begun 3 June, finished 29 December")
    #expect(Say.span(day(2025, 6, 3), day(2026, 1, 2), calendar: c, locale: l) == "Begun 3 June 2025, finished 2 January 2026")
    #expect(Say.span(day(2026, 6, 3), day(2026, 6, 3), calendar: c, locale: l) == "Begun and finished 3 June")
  }
  @Test func trashingTheOpenPieceTakesItsLastWordsAlong() throws {
    defer { done() }
    let id = try m.store.create(title: "One", kind: .story, text: "Begun.").id; m.open(id)
    type(" Last."); m.trash(id)
    #expect(try m.project == nil && m.screen == .drawer && m.store.projects().isEmpty)
    let n = try #require(m.notices.first); #expect(n.action == "Put Back"); n.run?()
    #expect(try m.store.text(of: id) == "Begun. Last." && m.store.trashed().isEmpty)
  }
  @Test func wordsWithNowhereToGoGetAPieceOfTheirOwn() throws {
    defer { done() }
    let id = try m.store.create(title: "One", kind: .screenplay, text: "Begun.").id, other = try m.store.create(title: "Other", kind: .story, text: "x").id
    m.open(id); try FileManager.default.removeItem(at: m.store.library.appendingPathComponent(id))
    type(" Last."); m.open(other)
    #expect(try m.project?.id == other && texts() == ["Begun. Last.", "x"] && m.store.projects().first { $0.id != other }?.kind == .screenplay)
    // Nothing can be written at all: the piece stays open and keeps the words.
    let lib = m.store.library.path; type(" y"); m.flush()
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: lib); try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: lib + "/.tmp")
    type(" z"); m.showDrawer(); #expect(m.project?.id == other && m.editor.text == "x y z")
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: lib); try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: lib + "/.tmp")
    m.showDrawer(); #expect(try m.project == nil && m.store.text(of: other) == "x y z")
  }
  @Test func bringingSomethingUnfinished() throws {
    defer { done() }
    func file(_ n: String, _ d: Data) throws -> URL { let u = home.appendingPathComponent(n); try d.write(to: u); return u }
    m.prefs.chosenPaper = false; m.prefs.step = .page; m.screen = .firstRun
    let bad = try file("picture.txt", Data([0x89, 0, 1, 2, 0xFF, 0xFE, 0, 0, 7]))
    m.bringUnfinished(on: .typewriter, [bad])
    #expect(try m.screen == .firstRun && m.prefs.step == .page && m.notices.count == 1 && m.store.projects().isEmpty)
    let old = "Café, she said.\r\nAnd then".data(using: .windowsCP1252)!, u = try file("Old draft.txt", old), empty = try file("empty.txt", Data())
    m.bringUnfinished(on: .typewriter, [bad, u])
    #expect(m.screen == .writing && m.prefs.step == .going && m.prefs.paper == .typewriter && m.project?.title == "Old draft" && m.editor.text == "Café, she said.\nAnd then")
    #expect(try Data(contentsOf: u) == old)
    m.bringUnfinished(on: .office, [empty]); #expect(m.project?.title == "empty" && m.editor.text == "")
  }
  @Test func whoOwesAnAnswer() throws {
    defer { done() }
    m.open(try m.store.create(title: "One", kind: .story, text: "The cup was there.").id)
    m.ask("Codex", "Is it his?")
    let q = try #require(m.notes.first), t = q.created
    #expect(q.to == "Codex" && !q.quote.isEmpty)
    #expect(m.waiting(on: q, now: t + 119) == nil && m.waiting(on: q, now: t + 121) == "Codex")
    _ = m.answered(q, "It was.", by: "Codex"); #expect(m.waiting(on: q, now: t + 500) == nil)
    m.ask("Codex", "Sure?", about: q); #expect(m.waiting(on: q, now: Date() + 200) == "Codex")
    #expect(m.editor.text == "The cup was there.")
  }
}
