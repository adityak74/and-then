import ATCore
import SwiftUI

/// The first run is a first piece of writing. Each step waits for the writer, and Escape ends it at any point.
enum Beginning: Int { case page, question, going, drawing, eyes, done }

/// One quiet line at the foot of the page. It never covers text, never makes a sound and never takes focus.
struct Whisper: Equatable { var id = UUID(); var text: String }

enum NextLine {
  /// Notes that begin like this are a line the writer left for next time.
  static let mark = "And then: "
  static func of(_ notes: [Note]) -> String? { notes.last { $0.author == "you" && $0.status == .open && $0.text.hasPrefix(mark) }.map { String($0.text.dropFirst(mark.count)) } }
}

extension AppModel {
  func whisper(_ text: String, for seconds: Double?) {
    let w = Whisper(text: text)
    withAnimation(.easeInOut(duration: 0.6)) { foot = w }
    timers["whisper"]?.cancel(); timers["whisper"] = nil
    if let seconds { after("whisper", seconds) { [weak self] in self?.unwhisper(w.id) } }
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.low.rawValue])
  }
  func unwhisper(_ id: UUID? = nil) { if foot != nil, id == nil || foot?.id == id { withAnimation(.easeInOut(duration: 0.6)) { foot = nil } } }

  // MARK: The beginning

  /// After the page is chosen: an empty page, a caret, and one question outside the text.
  func beginWriting(on p: Paper) {
    dress(p); prefs.chosenPaper = true; prefs.stripOn = false; prefs.asked = 0; prefs.step = .question
    begin(.story)
  }
  func bringUnfinished(on p: Paper, _ urls: [URL]) {
    dress(p); prefs.stripOn = false; prefs.asked = 2; prefs.step = .going
    let before = project?.id
    importFiles(urls)
    guard project?.id != before, project != nil else { if !prefs.chosenPaper || screen == .firstRun { prefs.step = .page }; return }
    after("pause", 1.2) { [weak self] in self?.pause() }
  }
  func skipBeginning() {
    guard prefs.step != .done else { return }
    let start = prefs.step == .page
    prefs.step = .done; prefs.stripOn = true; needs = nil; unwhisper()
    if start { prefs.chosenPaper = true; refreshPieces(); withAnimation(Motion.room) { screen = project == nil ? .drawer : .writing } }
  }
  func showBeginningAgain() {
    guard leave() else { return }
    showing = nil; needs = nil; unwhisper()
    prefs.step = .page
    withAnimation(Motion.room) { screen = .firstRun }
    window?.title = "And Then"
  }

  /// Called for every edit; cheap.
  func beginningHeard(_ delta: Int) {
    if prefs.step == .question, editor.length > 0 { withAnimation(.easeOut(duration: 0.7)) { prefs.step = .going } }
    if greeting != nil { withAnimation(.easeOut(duration: 0.7)) { greeting = nil } }
    after("pause", prefs.step == .done ? 7 : 3) { [weak self] in self?.pause() }
    after("longPause", 50) { [weak self] in self?.longPause() }
  }
  /// The writer has stopped for a moment.
  func pause() {
    guard screen == .writing, showing == nil, asking == nil else { return }
    switch prefs.step {
    case .page, .question, .drawing, .eyes: return
    case .going:
      let n = Beats.words(editor.text)
      if n >= 40 { firstPanel(); return }
      if prefs.asked < 2, n >= 4 { prefs.asked += 1; whisper("And then?", for: 9) }
    case .done: teach(); offerReel()
    }
  }
  private func firstPanel() {
    guard needs == nil, jobs.isEmpty else { return }
    guard prefs.model.draws else { prefs.step = .done; return }      // nobody draws: the first run ends with the writing
    after("firstPanel", 0) { [weak self] in
      Task { @MainActor in
        guard let self else { return }
        let s = await self.studio.status()
        guard self.prefs.step == .going, self.screen == .writing else { return }
        if s.ready { self.drawFirst() } else { withAnimation(Motion.card) { self.needs = s.message } }
      }
    }
  }
  private func drawFirst() {
    guard let b = beats.last(where: { Beats.words($0.text) >= 40 }) ?? caretBeat else { return }
    prefs.step = .drawing
    show(.strip)
    whisper("Drawing what you wrote. Keep going.", for: nil)
    drawTask = Task {
      do {
        _ = try await draw(b)
        unwhisper()
        guard prefs.step == .drawing else { return }
        prefs.step = .eyes
        // The panel is the reward: leave it alone with the writer before saying anything else.
        after("eyes", 7) { [weak self] in
          guard let self, self.prefs.step == .eyes, self.screen == .writing, self.card == nil else { return }
          self.whisper("Press Command-1 to see this through someone else’s eyes.", for: 60)
          self.after("eyesEnd", 61) { [weak self] in if self?.prefs.step == .eyes { self?.prefs.step = .done } }
        }
      } catch {
        unwhisper()
        if prefs.step == .drawing { prefs.step = .done }
        if !(error is CancellationError) { say(plain(error)) }
      }
    }
  }
  func checkAgain() {
    Task {
      let s = await studio.status()
      guard needs != nil else { return }
      if s.ready { withAnimation(Motion.card) { needs = nil }; drawFirst() } else { withAnimation(Motion.quick) { needs = s.message } }
    }
  }
  func later() { withAnimation(Motion.card) { needs = nil }; prefs.step = .done; prefs.stripOn = true; focusText() }

  // MARK: One thing at a time, each once ever

  func learned(_ l: Lens) {
    if !prefs.taught.contains(l.rawValue) { prefs.taught.append(l.rawValue) }
    if prefs.step == .eyes, l == .pov { prefs.step = .done }
    if foot?.text.hasPrefix("Press Command-") == true || foot?.text.hasPrefix("Command-") == true { unwhisper() }
  }
  private func teach() {
    guard !taughtNow, foot == nil, storyLine == nil, card == nil, word == nil, jobs.isEmpty, let p = passage() else { return }
    if fresh(.factcheck), p.text.range(of: #"\b(1[0-9]{3}|20[0-9]{2})\b|\b[0-9][0-9.,]* ?(%|percent|million|billion|km|miles|metres|meters)"#, options: .regularExpression) != nil { hint(.factcheck, "Press Command-3 to check that against real sources."); return }
    if fresh(.pov), words > 120 { hint(.pov, "Press Command-1 to see this through someone else’s eyes."); return }
    if fresh(.reader), words > 400 { hint(.reader, "Press Command-5 to hear from someone reading this for the first time."); return }
    if fresh(.extend), words > 200, p.text.count < 120 { hint(.extend, "Press Command-2 to stay in this moment a little longer.") }
  }
  func longPause() {
    guard prefs.step == .done, screen == .writing, !taughtNow, foot == nil, storyLine == nil, card == nil, word == nil, fresh(.question), words > 60, NSApp.isActive || Prefs.isTest else { return }
    hint(.question, "Press Command-4 for one question about this.")
  }
  private func fresh(_ l: Lens) -> Bool { !prefs.taught.contains(l.rawValue) }
  private func hint(_ l: Lens, _ t: String) { taughtNow = true; prefs.taught.append(l.rawValue); whisper(t, for: 16) }

  /// A chapter with enough panels says so once.
  private func offerReel() {
    guard foot == nil, storyLine == nil, card == nil, let p = project, let b = caretBeat else { return }
    let key = "\(p.id)#\(b.chapter)"
    guard !prefs.playable.contains(key), beats.filter({ $0.chapter == b.chapter && matches[$0.id] != nil }).count >= 5 else { return }
    prefs.playable.append(key)
    let title = chapters.first { $0.id == b.chapter }?.title ?? ""
    whisper(title.isEmpty ? "This piece can play." : "\(title) can play.", for: 14)
  }

  // MARK: A line for next time

  /// Going back in the middle of something: one optional line first, only if something was written this time.
  func goBack() {
    if screen == .writing, leaving == nil, prefs.step == .done, edits > 0, edits != askedAt, words >= 20, project?.finished == false, showing == nil { askedAt = edits; closeCard(); word = nil; editor.showEnd(); withAnimation(Motion.quick) { leaving = "" } } else { leaving = nil; showDrawer() }
  }
  func leaveLine(_ text: String) {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    leaving = nil
    if !t.isEmpty, let p = project {
      notes.removeAll { $0.author == "you" && $0.status == .open && $0.text.hasPrefix(NextLine.mark) }
      addNote(Note(author: "you", kind: .note, quote: "", text: NextLine.mark + t))
      flush(); _ = p
    }
    showDrawer()
  }

  // MARK: Words

  func lookUp(_ asked: String? = nil) {
    guard screen == .writing else { return }
    if let asked { guard word != nil else { return }; withAnimation(Motion.quick) { word!.show(asked) }; keepWord(); return }
    var r = editor.view.selectedRange()
    if r.length == 0 || r.length > 60 {
      var at = min(r.location, max(0, editor.length - 1))
      func letter(_ i: Int) -> Bool { i >= 0 && i < editor.length && UnicodeScalar(editor.ns.character(at: i)).map { CharacterSet.alphanumerics.contains($0) } ?? true }
      if !letter(at), letter(at - 1) { at -= 1 }
      guard editor.length > 0, letter(at) else { return }
      r = editor.view.selectionRange(forProposedRange: NSRange(location: at, length: 0), granularity: .selectByWord)
    }
    let t = editor.ns.substring(with: r)
    closeCard()
    withAnimation(Motion.card) { word = WordCard(text: t, range: r) }
    keepWord()
  }
  func keepWord() {
    guard let id = word?.id else { return }
    after("word", 25) { [weak self] in guard let self, self.word?.id == id else { return }; if self.cardHovered { self.keepWord() } else { self.closeWord() } }
  }
  func closeWord() { if word != nil { cardHovered = false; withAnimation(Motion.card) { word = nil } } }
  /// The writer's own click, and one undo away.
  func useWord() {
    guard let w = word, NSMaxRange(w.range) <= editor.length, editor.ns.substring(with: w.range) == w.text else { closeWord(); return }
    var new = w.shown
    if w.text.first?.isUppercase == true { new = new.capitalizedFirst }
    closeWord()
    editor.apply(new, over: w.range, name: "Use Word"); focusText()
  }
}

struct WordCard: Identifiable {
  var id = UUID()
  var text: String, range: NSRange
  var shown: String, entry: WordEntry?, system: String?
  var all = false, typed = 0
  init(text: String, range: NSRange) { self.text = text; self.range = range; shown = text; show(text) }
  mutating func show(_ w: String) {
    shown = w; all = false; system = nil
    entry = WordBook.shared.look(w)
    if entry == nil { system = WordBook.system(w) }
  }
  var differs: Bool { shown.lowercased() != text.lowercased() }
}
