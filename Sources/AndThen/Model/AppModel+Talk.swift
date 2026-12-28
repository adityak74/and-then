import ATCore
import SwiftUI

/// The writer and connected agents, talking about the draft in the margin.
extension AppModel {
  var agentsHere: [String] { server?.listeningAgents ?? [] }

  /// The note a thread hangs from.
  func root(of n: Note) -> Note {
    var n = n, seen = Set<String>()
    while let up = n.replyTo, seen.insert(n.id).inserted, let p = notes.first(where: { $0.id == up }) { n = p }
    return n
  }
  func replies(to id: String) -> [Note] { notes.filter { $0.replyTo != nil && $0.id != id && root(of: $0).id == id }.sorted { $0.created < $1.created } }
  /// The name of whoever still owes the writer an answer, once two minutes have gone by.
  func waiting(on n: Note, now: Date) -> String? {
    guard let last = ([n] + replies(to: n.id)).last, last.author == "you", let to = last.to, now.timeIntervalSince(last.created) > 120 else { return nil }
    return to
  }

  func ask(_ agent: String, _ text: String, about n: Note? = nil) {
    guard project != nil else { return }
    let quote: String
    if let n { quote = n.quote } else if let p = passage() { quote = AppModel.anchor(p.text) } else { say("Write a line first, so the question has something to stand beside."); return }
    let q = Note(author: "you", kind: .note, quote: quote, text: text, to: agent, replyTo: n?.id)
    addNote(q)
    emit(.writerAsked, ["note_id": q.id, "to": agent, "text": text, "quote": quote])
    if n == nil { whisper("Asked \(agent)", for: 5) }
  }

  /// An agent's answer. It is kept in the margin at once and shown on the card at the next pause.
  func answered(_ n: Note, _ text: String, by who: String) -> Note {
    let a = Note(author: who, kind: .note, quote: n.quote, text: text, replyTo: n.id), piece = project?.id
    addNote(a)
    Task {
      for _ in 0..<240 where Date().timeIntervalSince(lastKey) < 2 || cardHovered || asking != nil || leaving != nil { try? await Task.sleep(nanoseconds: 500_000_000) }
      if case .loading = card?.phase { return }                   // the writer is waiting for something else; the margin has it
      guard project?.id == piece, screen == .writing, showing == nil, openNote != root(of: n).id else { return }
      let at = find(n.quote).first ?? NSRange(location: min(editor.view.selectedRange().location, editor.length), length: 0)
      word = nil
      let c = CardState(lens: .ask, ask: n.text, passage: n.quote, range: at, phase: .result(LensResult(headline: n.text, items: [LensItem(label: "", text: text)])), arrived: Date(), by: who)
      withAnimation(Motion.card) { card = c }
      expire(c.id)
      NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: "\(who) answered", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
    return a
  }
}

/// A note with everything said under it, and a line to answer in when somebody is there to hear it.
struct Thread_: View {
  @Environment(AppModel.self) private var model
  let note: Note
  @State private var text = ""
  @State private var to = ""
  var body: some View {
    let here = model.agentsHere, all = model.replies(to: note.id)
    VStack(alignment: .leading, spacing: 10) {
      ForEach(all) { r in
        VStack(alignment: .leading, spacing: 2) {
          Text(r.author == "you" ? "You" : r.author.capitalizedFirst).font(.subheadline.weight(.semibold)).foregroundStyle(r.author == "you" ? AnyShapeStyle(.secondary) : AnyShapeStyle(model.color(r.author).color))
          Text(r.text).font(.body).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
      }
      TimelineView(.periodic(from: .now, by: 10)) { t in if let who = model.waiting(on: note, now: t.date) { Text("Waiting for \(who)").font(.subheadline).foregroundStyle(.secondary) } }
      if !here.isEmpty {
        HStack(spacing: 8) {
          TextField("Reply to \(target(here))", text: $text).textFieldStyle(.roundedBorder).onSubmit { send(here) }.accessibilityIdentifier("note.reply")
          if here.count > 1 { Picker("To", selection: Binding(get: { target(here) }, set: { to = $0 })) { ForEach(here, id: \.self) { Text($0).tag($0) } }.labelsHidden().fixedSize() }
        }
      }
    }
  }
  private func target(_ here: [String]) -> String { here.contains(to) ? to : here.first { n in n == note.to || n == note.author } ?? here[0] }
  private func send(_ here: [String]) {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }
    text = ""; model.ask(target(here), t, about: note)
  }
}
