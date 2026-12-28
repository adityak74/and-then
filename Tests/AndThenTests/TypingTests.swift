import AppKit
import ATCore
import Testing
@testable import AndThen

/// Every edit is made through the text view, as the keyboard does it, and compared with the same edit on a plain string.
@MainActor private final class Desk {
  let editor = EditorController(paper: .office, scale: 1, face: "")
  var text: String, caret = 0, wrong: [String] = []
  private var past: [String] = []
  var view: DraftTextView { editor.view }

  init(_ text: String, _ kind: WorkKind) {
    self.text = text
    editor.load(text, kind: kind, caret: 0)
    editor.undo.removeAllActions(); editor.undo.groupsByEvent = false      // each edit is one step here
  }
  func put(_ at: Int) { caret = min(at, (text as NSString).length); view.setSelectedRange(NSRange(location: caret, length: 0)) }
  private func step(_ what: String, _ new: String, _ length: Int, back: Int = 0, _ act: () -> Void) {
    past.append(text)
    view.breakUndoCoalescing(); editor.undo.beginUndoGrouping(); act(); view.breakUndoCoalescing(); editor.undo.endUndoGrouping()
    text = (text as NSString).replacingCharacters(in: NSRange(location: caret - back, length: length), with: new)
    caret += (new as NSString).length - back
    check(what)
  }
  func check(_ what: String) {
    let at = view.selectedRange()
    if editor.text != text { wrong.append("\(what): text \(editor.text.debugDescription), not \(text.debugDescription)"); text = editor.text }
    if at != NSRange(location: caret, length: 0) { wrong.append("\(what): caret \(at), not \(caret)"); caret = at.location }
  }
  func type(_ s: String) { for c in s { step("typed \(c)", String(c), 0) { if c == "\n" { view.insertNewline(nil) } else { view.insertText(String(c), replacementRange: NSRange(location: NSNotFound, length: 0)) } } } }
  func delete() { guard caret > 0 else { return }; step("deleted", "", 1, back: 1) { view.deleteBackward(nil) } }
  func deleteForward() { guard caret < (text as NSString).length else { return }; step("deleted forwards", "", 1) { view.deleteForward(nil) } }
  func paste(_ s: String) {
    let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
    board.setString(s, forType: .string)
    step("pasted", s, 0) { _ = view.readSelection(from: board, type: .string) }
  }
  /// An input method shows its unfinished word in the text, changes it, and then puts the finished one in its place.
  func compose(_ parts: [String], _ end: String) {
    let none = NSRange(location: NSNotFound, length: 0), from = caret, before = text as NSString
    step("composed \(end)", end, 0) {
      for p in parts {
        view.setMarkedText(p, selectedRange: NSRange(location: (p as NSString).length, length: 0), replacementRange: none)
        let now = before.replacingCharacters(in: NSRange(location: from, length: 0), with: p), at = from + (p as NSString).length
        if editor.text != now || view.selectedRange().location != at { wrong.append("composing \(p): caret \(view.selectedRange()), not \(at), in \(editor.text.debugDescription)") }
      }
      view.insertText(end, replacementRange: none)
    }
  }
  func undoAll() {
    while let was = past.popLast() {
      editor.undo.undo()
      if editor.text != was { wrong.append("undo: \(editor.text.debugDescription), not \(was.debugDescription)"); return }
    }
  }
}

private let drafts: [(name: String, kind: WorkKind, text: String)] = [
  ("story", .story, "# The cup\n\nPlain *slanted* and **heavy** words.\nA second line.\n\n***\n\n> Quoted.\n\nThe last one."),
  ("screenplay", .screenplay, "INT. FERRY - NIGHT\n\nIris counts coins.\n\nIRIS\n(low)\nYou took it.\n\nThe machine hums."),
  ("Arabic", .story, "كان الإبريق على النار.\n\nوالمطر ينزل على الزجاج.\n\nلم يكن أحد قادما."),
]

@MainActor @Suite(.serialized) struct TypingTests {
  /// The start, the middle and the end of every paragraph, empty ones included. The last come first, so that the places stay right.
  private func places(_ t: String) -> [Int] {
    let s = t as NSString; var all: Set<Int> = [], i = 0
    while i < s.length {
      var end = 0, body = 0
      s.getParagraphStart(nil, end: &end, contentsEnd: &body, for: NSRange(location: i, length: 0))
      all.formUnion([i, (i + body) / 2, body]); i = end
    }
    return all.sorted(by: >)
  }
  private func everywhere(_ n: Int, _ act: (Desk, Bool) -> Void) {
    let d = drafts[n], desk = Desk(d.text, d.kind)
    for p in places(d.text) { desk.put(p); act(desk, d.name == "Arabic") }
    #expect(desk.wrong.isEmpty, "\(d.name): \(desk.wrong.count) wrong, first: \(desk.wrong.first ?? "")")
    desk.undoAll()
    #expect(desk.wrong.isEmpty && desk.editor.text == d.text, "\(d.name): \(desk.wrong.last ?? "")")
  }

  @Test(arguments: drafts.indices) func typing(n: Int) { everywhere(n) { $0.type($1 ? "ثم مطر" : "and *so* on") } }
  @Test(arguments: drafts.indices) func newLines(n: Int) { everywhere(n) { $0.type($1 ? "\nثم" : "a\nb\n\n# c") } }
  @Test(arguments: drafts.indices) func deleting(n: Int) { everywhere(n) { d, _ in d.delete(); d.delete(); d.deleteForward() } }
  @Test(arguments: drafts.indices) func pasting(n: Int) { everywhere(n) { $0.paste($1 ? "سطر\n\nسطر آخر" : "one line"); $0.paste("two\n\nthree"); $0.type("x") } }
  @Test(arguments: drafts.indices) func composing(n: Int) { everywhere(n) { d, _ in d.compose(["k", "か", "かn", "かん"], "漢字"); d.type("a") } }

  /// A note stays under its own words while its paragraph is written in.
  @Test func marksStayOnTheirWords() {
    let d = Desk("Alpha beta gamma delta.", .story), words = NSRange(location: 6, length: 10)
    #expect(EditorController.shift(words, at: 5, old: 0, new: 3) == NSRange(location: 9, length: 10))
    var seen: [NSRange] = []
    d.editor.onEdit = { r, _ in seen.append(r) }
    d.put(5); d.type("xy")
    #expect(seen == [NSRange(location: 5, length: 1), NSRange(location: 6, length: 1)])
  }
}

@MainActor @Suite(.serialized) struct FindTests {
  private func desk(_ t: String) -> (EditorController, Finder) {
    let e = EditorController(paper: .office, scale: 1, face: ""); e.load(t, kind: .story, caret: 0); e.undo.removeAllActions(); return (e, e.finder)
  }
  @Test func goesRoundWithoutMindingCapitalsOrAccents() {
    let (e, f) = desk("Café one, cafe two.\n\nCAFÉ three.")
    f.text = "cafe"
    #expect(f.found.map(\.location) == [0, 10, 21])
    f.next(); #expect(e.view.selectedRange() == NSRange(location: 0, length: 4) && f.at == 0)
    f.next(); f.next(); #expect(f.at == 2)
    f.next(); #expect(f.at == 0)
    f.previous(); #expect(f.at == 2)
    f.text = "tea"; #expect(f.found.isEmpty && f.at == nil)
  }
  @Test func replacingAllIsOneUndo() {
    let t = "a cat, a cat.\n\nCat.", (e, f) = desk(t)
    e.undo.groupsByEvent = false
    f.text = "cat"; f.with = "catcat"; f.replaceAll()
    #expect(e.text == "a catcat, a catcat.\n\ncatcat.")
    e.undo.undo(); #expect(e.text == t)
  }
}
