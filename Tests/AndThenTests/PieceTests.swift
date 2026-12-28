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
