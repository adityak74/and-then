import AppKit
import ATCore
import SwiftUI

extension Lens {
  /// The few words on the control.
  var short: String { switch self { case .pov: return "Point of View"; case .extend: return "Extend"; case .factcheck: return "Fact Check"; case .question: return "Question"; case .reader: return "First Reader"; case .ask: return "Ask" } }
  var menuTitle: String { switch self { case .pov: return "Another Point of View"; case .extend: return "Extend"; case .factcheck: return "Fact Check"; case .question: return "Ask Me Something"; case .reader: return "First Reader"; case .ask: return "Ask Anything…" } }
  var waiting: String {
    switch self {
    case .pov: return "Looking from where someone else stands"
    case .extend: return "Looking for more room in this moment"
    case .factcheck: return "Checking the claims and finding sources"
    case .question: return "Thinking of one good question"
    case .reader: return "Reading it for the first time"
    case .ask: return "Reading the passage"
    }
  }
}

extension AppModel {
  /// The selection, or the paragraph with the caret, or the nearest one before it that has words.
  func passage() -> (text: String, range: NSRange)? {
    let s = editor.ns
    var r = editor.view.selectedRange()
    if r.length > 0, !Styler.blank(s, r) { return trim(r) }
    guard s.length > 0 else { return nil }
    r = s.paragraphRange(for: NSRange(location: min(r.location, s.length), length: 0))
    while Styler.blank(s, r), r.location > 0 { r = s.paragraphRange(for: NSRange(location: r.location - 1, length: 0)) }
    return Styler.blank(s, r) ? nil : trim(r)
  }
  private func trim(_ r: NSRange) -> (String, NSRange) {
    let s = editor.ns; var a = r.location, b = NSMaxRange(r)
    func space(_ i: Int) -> Bool { UnicodeScalar(s.character(at: i)).map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false }
    while a < b, space(a) { a += 1 }
    while b > a, space(b - 1) { b -= 1 }
    let t = NSRange(location: a, length: b - a)
    return (s.substring(with: t), t)
  }

  func look(_ lens: Lens, ask: String = "") {
    guard screen == .writing else { return }
    Task { _ = try? await run(lens, ask: ask, at: nil) }
  }
  func lookAgain(as person: String) {
    guard let c = card else { return }
    Task { _ = try? await run(.pov, ask: person, at: (c.passage, c.range)) }
  }

  /// Runs a lens and shows its card. Anything already running is let go first.
  @discardableResult func run(_ lens: Lens, ask: String, at place: (text: String, range: NSRange)?, agent: String? = nil) async throws -> LensResult {
    lensTask?.cancel()
    guard let p = project else { throw ATError("No piece is open. Use open_project first.") }
    guard let (text, range) = place ?? passage() else {
      let m = "There is nothing on the page yet. Write a line, then look again."
      withAnimation(Motion.card) { card = CardState(lens: lens, ask: ask, passage: "", range: NSRange(location: 0, length: 0), phase: .failed(m), arrived: Date()) }
      expire(card!.id)
      throw ATError(m)
    }
    if focusMode { setFocus(false) }
    word = nil; learned(lens)
    bringIntoView(range)
    let state = CardState(lens: lens, ask: ask, passage: text, range: range)
    withAnimation(Motion.card) { card = state }
    emit(.lensOpened, ["lens": lens.rawValue, "passage": String(text.prefix(400)), "by": agent ?? "you"])
    let end = NSMaxRange(range)
    let request = LensRequest(lens: lens, passage: text, before: before(range.location), after: editor.ns.substring(with: NSRange(location: end, length: min(1500, editor.length - end))), title: p.title, kind: p.kind, ask: ask)
    let studio = self.studio
    let task = Task { try await studio.look(request) }
    lensTask = task
    do {
      let r = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
      try Task.checkCancellation()
      if card?.id == state.id { finish(state.id, .result(r)) }
      emit(.lensResult, ["lens": lens.rawValue, "headline": r.headline])
      return r
    } catch {
      let stopped = error is CancellationError || task.isCancelled
      if card?.id == state.id { if stopped { closeCard() } else { finish(state.id, .failed(plain(error))) } }
      throw stopped ? ATError("The writer moved on before this was ready.") : error
    }
  }
  private func finish(_ id: UUID, _ phase: CardState.Phase) {
    withAnimation(Motion.card) { card?.phase = phase; card?.arrived = Date(); card?.typed = 0 }
    if case .result(let r) = phase { NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: r.headline, .priority: NSAccessibilityPriorityLevel.medium.rawValue]) }
    expire(id)
  }
  /// The card leaves by itself after about 25 seconds without the pointer on it.
  func expire(_ id: UUID) {
    Task {
      var left = 25.0
      while left > 0 {
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard card?.id == id else { return }
        if !cardHovered { left -= 0.5 }
      }
      closeCard()
    }
  }
  func closeCard() {
    guard let c = card else { return }
    if case .loading = c.phase { lensTask?.cancel() } else { lastCard = c }
    cardHovered = false
    withAnimation(Motion.card) { card = nil }
  }
  private func bringIntoView(_ r: NSRange) {
    let s = editor.span(r), g = editor.geometry
    if s.bottom < g.scrollY + 80 || s.bottom > g.scrollY + g.view.height - 90 { editor.center(NSMaxRange(r)) }
  }
  func recallCard() {
    guard card == nil, var c = lastCard, screen == .writing else { return }
    c.id = UUID(); c.arrived = Date(); c.typed = 0
    c.range = find(c.passage).first ?? NSRange(location: min(c.range.location, editor.length), length: 0)
    withAnimation(Motion.card) { card = c }
    bringIntoView(c.range)
    expire(c.id)
  }

  /// The words Keep and Insert work with: the picked item, or everything the card says.
  func cardWords(_ c: CardState) -> String {
    guard case .result(let r) = c.phase else { return "" }
    if r.items.isEmpty { return r.headline }
    if c.lens == .factcheck || c.lens == .reader { return r.items.map { [$0.label, $0.text].filter { !$0.isEmpty }.joined(separator: ": ") }.joined(separator: "\n") }
    return r.items[min(c.pick, r.items.count - 1)].text
  }
  func keepCard() {
    guard let c = card else { return }
    let quote = AppModel.anchor(c.passage)
    addNote(Note(author: "claude", kind: .note, quote: quote, text: cardWords(c)))
    closeCard()
  }
  /// Only ever runs from the writer's own click.
  func insertCard() {
    guard let c = card else { return }
    let s = editor.ns, end = min(NSMaxRange(s.paragraphRange(for: NSRange(location: min(NSMaxRange(c.range), s.length), length: 0))), s.length)
    let atBreak = end > 0 && s.character(at: end - 1) == 10
    let gap = project?.kind == .screenplay ? "\n" : "\n"
    let words = cardWords(c)
    closeCard()
    editor.apply(atBreak ? gap + words + "\n" : "\n" + gap + words, over: NSRange(location: end, length: 0), name: "Insert")
  }
  /// A passage short enough to underline: the last sentence of a long one.
  static func anchor(_ t: String) -> String {
    guard t.count > 220 else { return t }
    var last = t
    t.enumerateSubstrings(in: t.startIndex..., options: .bySentences) { s, _, _, _ in if let s, s.count > 12 { last = s.trimmingCharacters(in: .whitespacesAndNewlines) } }
    return last.count > 260 ? String(last.prefix(200)) : last
  }

  // MARK: The question field

  func startAsking(_ what: AskFor) { guard screen == .writing else { return }; stir(); withAnimation(Motion.quick) { asking = what } }
  func stopAsking() { withAnimation(Motion.quick) { asking = nil }; focusText() }
  func answer(_ text: String) {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines), what = asking
    stopAsking()
    guard !t.isEmpty else { return }
    if what == .question { if askTo.isEmpty { look(.ask, ask: t) } else { ask(askTo, t) } } else if let p = passage() { addNote(Note(author: "you", kind: .note, quote: AppModel.anchor(p.text), text: t)) } else { say("Write a line first, so the note has something to stand beside.") }
  }

  // MARK: Margin

  func find(_ quote: String) -> [NSRange] {
    guard !quote.isEmpty else { return [] }
    let s = editor.ns; var out: [NSRange] = [], from = 0
    while from < s.length, out.count < 50 {
      let r = s.range(of: quote, options: .literal, range: NSRange(location: from, length: s.length - from))
      if r.location == NSNotFound { break }
      out.append(r); from = r.location + max(1, r.length)
    }
    return out
  }
  var openNotes: [Note] { notes.filter { $0.status == .open } }
  func color(_ author: String) -> RGB { palette.voice(author, slot: prefs.slot(for: author)) }

  /// Finds every open note's words again and underlines them. A mark that is still in place keeps its place.
  func marks() {
    var m: [Mark] = []
    if project?.finished != true { for n in openNotes where n.replyTo == nil && !n.quote.isEmpty {
      let known = editor.view.marks.first { $0.id == n.id }?.range
      let r: NSRange
      if let k = known, NSMaxRange(k) <= editor.length, editor.ns.substring(with: k) == n.quote { r = k } else if let f = find(n.quote).min(by: { abs($0.location - (known?.location ?? $0.location)) < abs($1.location - (known?.location ?? $1.location)) }) { r = f } else { continue }
      m.append(Mark(id: n.id, range: r, color: color(n.author), style: openNote == n.id ? .underline : .pencil))
    } }
    for p in pointers { if let k = editor.view.marks.first(where: { $0.id == p.id }) { m.append(k) } }
    if shown, let k = editor.view.marks.first(where: { $0.id == AppModel.shownMark }) { m.append(k) }
    editor.view.marks = m
    editor.geometry.layout += 1
  }
  func addNote(_ n: Note) {
    guard let p = project else { return }
    notes.append(n); saveNotes(p.id); marks()
    emit(.noteAdded, ["id": p.id, "note_id": n.id, "author": n.author, "kind": n.kind.rawValue])
  }
  private func saveNotes(_ id: String) { do { try store.saveNotes(notes, for: id) } catch { say(plain(error)) } }
  func resolve(_ id: String, _ status: Note.Status) {
    guard let p = project, let i = notes.firstIndex(where: { $0.id == id }) else { return }
    notes[i].status = status; openNote = nil
    let under = Set(replies(to: id).map(\.id)); for k in notes.indices where under.contains(notes[k].id) { notes[k].status = status }
    saveNotes(p.id); marks()
    if status != .open { emit(.noteResolved, ["id": p.id, "note_id": id, "status": status.rawValue, "author": notes[i].author]) }
  }
  func accept(_ id: String) {
    guard let n = notes.first(where: { $0.id == id }), n.kind == .proposal, let new = n.replacement else { return }
    let all = find(n.quote), place = editor.view.marks.first { $0.id == id }?.range
    let anchored = place.flatMap { r in all.contains(r) ? r : nil }
    guard let r = anchored ?? (all.count == 1 ? all[0] : nil) else { openNote = nil; say(all.isEmpty ? "Those words have changed since, so the edit was not made. The note is still in the margin." : "Those words appear more than once now, so the edit was not made."); return }
    guard editor.apply(new, over: r, name: "Accept Proposal") else { return }
    resolve(id, .accepted)
    // Undoing the edit puts the proposal back in the margin as well.
    editor.undo.registerUndo(withTarget: self) { m in MainActor.assumeIsolated { m.after("reopen", 0.01) { m.resolve(id, .open) } } }
    editor.undo.setActionName("Accept Proposal")
  }
}
