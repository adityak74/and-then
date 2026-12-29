import ATCore
import Foundation

// MARK: What the panel shows

extension StoryModel {
  struct Tie: Identifiable { var id: String, other: StoryElement, text: String, isCertain: Bool }

  var isEmpty: Bool { !memory.elements.contains { $0.call != .dismissed } && memory.threads.isEmpty && memory.events.isEmpty }
  /// Everyone and everything, in the order they enter the draft.
  var cast: [StoryElement] {
    let live = memory.elements.filter { $0.call != .dismissed }
    let first = live.map { e in e.entries.compactMap { places[$0.id] }.min() ?? Int.max }
    return zip(live, first).enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
  }
  /// Nothing it rested on is still on the page, and the writer has not kept it.
  func isGone(_ e: StoryElement) -> Bool { !e.isKept && !e.entries.isEmpty && !e.entries.contains { $0.onPage || $0.isOwned } }
  func answer(to id: String) -> StoryEntry? { memory.allEntries.last { $0.answers == id && $0.holds } }

  typealias Question = (entry: StoryEntry, about: StoryElement?)
  private var questions: [Question] {
    let all: [Question] = memory.elements.filter { $0.call != .dismissed }.flatMap { e in e.entries.map { ($0, e) } } + memory.threads.filter { !$0.isMentorQuestion || $0.isOwned }.map { ($0, nil) }
    let some = all.filter { $0.entry.standing == .open && $0.entry.call != .dismissed && ($0.entry.onPage || $0.entry.isOwned) }
    let by = Dictionary(some.map { ($0.entry.id, $0) }) { a, _ in a }
    return ordered(some.filter { $0.about == nil }.map(\.entry)).compactMap { by[$0.id] } + ordered(some.filter { $0.about != nil }.map(\.entry)).compactMap { by[$0.id] }
  }
  var openQuestions: [Question] { questions.filter { answer(to: $0.entry.id) == nil } }
  var answeredQuestions: [Question] { questions.filter { answer(to: $0.entry.id) != nil } }
  var mentorQuestion: StoryEntry? { memory.threads.last { $0.isMentorQuestion && $0.call == .none } }
  var pieceNotes: [StoryEntry] { ordered(memory.threads.filter { $0.standing != .open && !$0.isWorking && $0.answers == nil && $0.call != .dismissed && ($0.standing != .possible || $0.call == .confirmed) }) }
  func ideas(about id: String?) -> [StoryEntry] { (id == nil ? memory.threads : element(id)?.entries ?? []).filter { $0.standing == .possible && $0.call == .none } }

  /// How an element and its ties have evolved. Answers stand with their questions, possibilities apart.
  func timeline(of e: StoryElement) -> [StoryEntry] {
    let shown = Set(memory.elements.filter { $0.call != .dismissed }.map(\.id))
    let ties = memory.links.filter { ($0.from == e.id || $0.to == e.id) && shown.contains($0.from) && shown.contains($0.to) && !$0.entry.isSame }.map(\.entry)
    let all = (e.history + ties).filter { $0.call != .dismissed && ($0.standing != .possible || $0.call == .confirmed) }, ids = Set(all.map(\.id))
    return ordered(all.enumerated().sorted { ($0.element.created, $0.offset) < ($1.element.created, $1.offset) }.map(\.element).filter { a in !(a.answers.map { ids.contains($0) && answer(to: $0)?.id == a.id } ?? false) })
  }
  func sameAs(_ e: StoryElement) -> [StoryLink] {
    memory.links.filter { l in l.entry.isSame && l.entry.call == .none && l.entry.onPage && answer(to: l.entry.id) == nil && (l.from == e.id || l.to == e.id) && element(l.from == e.id ? l.to : l.from)?.call != .dismissed }
  }
  /// The latest that is known between this element and each other one. What is certain comes before a guess.
  func relations(of e: StoryElement) -> [Tie] {
    let list = memory.links.filter { ($0.from == e.id || $0.to == e.id) && !$0.entry.isSame && $0.entry.call != .dismissed && ($0.entry.onPage || $0.entry.isOwned) && answer(to: $0.entry.id) == nil }
    let rank = Dictionary(ordered(list.map(\.entry)).enumerated().map { ($1.id, $0) }) { a, _ in a }
    var best: [String: StoryLink] = [:]
    for l in list.sorted(by: { (rank[$0.entry.id] ?? 0) < (rank[$1.entry.id] ?? 0) }) {
      let o = l.from == e.id ? l.to : l.from
      if let had = best[o], had.entry.holds, !l.entry.holds { continue }
      best[o] = l
    }
    return cast.compactMap { o in best[o.id].map { Tie(id: $0.id, other: o, text: $0.entry.text, isCertain: $0.entry.holds) } }
  }
  func chapterTitle(_ i: Int) -> String? {
    guard draft.chapters.indices.contains(i) else { return nil }
    return draft.chapters[i].title.isEmpty ? (draft.chapters.count > 1 ? "Chapter \(i + 1)" : nil) : draft.chapters[i].title
  }
}
