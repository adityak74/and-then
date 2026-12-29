import ATCore
import Foundation

/// The story as a panel shows it, in plain values, for an app whose views are not written in Swift. The Mac's StoryView says the same things.
extension StoryModel {
  public func panel() -> [String: Any] {
    typealias Object = [String: Any]
    let article = project.kind == .article, live = cast
    func title(_ k: StoryElement.Kind) -> String { switch k { case .person: return "Person"; case .place: return "Place"; case .thing: return article ? "Thing or Source" : "Thing"; case .idea: return article ? "Claim" : "Idea" } }
    func plural(_ k: StoryElement.Kind) -> String { switch k { case .person: return "People"; case .place: return "Places"; case .thing: return article ? "Things and Sources" : "Things"; case .idea: return article ? "Claims" : "Ideas" } }
    func brief(_ e: StoryElement) -> Object { ["id": e.id, "kind": e.kind.rawValue, "name": e.name, "line": e.shownLine, "kept": e.isKept, "initials": Self.initials(e)] }

    func row(_ e: StoryEntry, about: StoryElement? = nil, when: String = "", known: String = "") -> Object {
      let answer = answer(to: e.id), guess = e.standing == .inferred && !e.isCanon && answer == nil, idea = e.standing == .possible && e.call != .confirmed
      let label: String
      if !e.onPage, !e.isOwned { label = "No longer on the page" }
      else if e.isWriters { label = e.standing == .open ? (answer == nil ? "Your question" : "You asked") : "In your words" }
      else if e.standing == .open { label = answer == nil ? "Unanswered" : "Answered" }
      else if e.call == .confirmed { label = e.standing == .possible ? "You adopted this" : e.standing == .inferred ? "You confirmed this" : "" }
      else if answer != nil { label = "First a guess" } else { label = guess ? "Perhaps" : idea ? "Only an idea" : "" }
      let agent = ["claude", "codex", "custom", "local", StoryEntry.writer].contains(e.author) ? "" : "from \(e.author)"
      var o: Object = ["id": e.id, "text": e.text, "quote": e.quote, "onPage": e.onPage, "label": label,
                       "caption": [about?.name ?? "", label == known ? "" : label, when == chapterTitle(e.chapter) ? "" : when, agent].filter { !$0.isEmpty }.joined(separator: " · "),
                       "quiet": guess || idea || !(e.onPage || e.isOwned) || (answer != nil && e.standing != .open), "decide": guess ? "Confirm" : idea ? "Adopt" : "",
                       "mark": e.standing == .open ? (answer == nil ? "open" : "answered") : guess || idea || answer != nil ? "guess" : e.isOwned ? "yours" : "fact"]
      if let answer { o["answer"] = ["id": answer.id, "text": answer.text, "quote": answer.quote] }
      if let about { o["about"] = ["id": about.id, "name": about.name] }
      return o
    }
    func rows(_ list: [StoryEntry], when: [String: String] = [:]) -> [Object] {
      let many = Set(list.map(\.chapter)).count > 1
      var said = Set<Int>()
      return list.map { e in
        var o = row(e, when: when[e.id] ?? "")
        if many, places[e.id] != nil, let t = chapterTitle(e.chapter), said.insert(e.chapter).inserted { o["chapter"] = t }
        return o
      }
    }

    var out: Object = ["empty": isEmpty, "article": article, "unread": unreadWords,
                       "kinds": StoryElement.Kind.allCases.map { ["id": $0.rawValue, "title": title($0), "plural": plural($0)] }]
    switch activity {
    case .idle: out["activity"] = "idle"
    case .reading: out["activity"] = "reading"
    case .thinking: out["activity"] = "thinking"
    case .catchingUp(let done): out["activity"] = "catchingUp"; out["done"] = done
    }
    if let problem { out["problem"] = problem }
    if let n = notice { var o: Object = ["id": n.id.uuidString, "text": n.text]; if let e = n.element { o["element"] = e }; out["notice"] = o }

    out["cast"] = live.filter { !isGone($0) }.map(brief)
    out["gone"] = live.filter(isGone).map(brief)
    let events = sortedEvents
    out["events"] = rows(events.map(\.entry), when: Dictionary(events.map { ($0.entry.id, $0.when) }) { a, _ in a })
    out["questions"] = openQuestions.map { row($0.entry, about: $0.about, known: "Unanswered") }
    out["answered"] = answeredQuestions.map { row($0.entry, about: $0.about, known: "Answered") }
    out["whole"] = rows(pieceNotes)
    out["ideas"] = rows(ideas(about: nil))
    out["clashes"] = liveClashes.map { ["id": $0.id, "text": $0.text, "first": $0.first, "second": $0.second] }
    out["working"] = memory.threads.filter { $0.isWorking && $0.call != .dismissed && $0.onPage }.suffix(2).map { ["id": $0.id, "text": $0.text, "quote": $0.quote] }
    if let q = mentorQuestion { out["mentor"] = row(q, when: "One question", known: "Unanswered") }
    out["aside"] = memory.elements.filter { $0.call == .dismissed && $0.mergedInto == nil }.map { ["id": $0.id, "text": $0.name] } + memory.allEntries.filter { $0.call == .dismissed }.map { ["id": $0.id, "text": $0.text] }

    if let e = element(selection), e.call != .dismissed {
      var o = brief(e)
      o["aliases"] = e.aliases
      o["same"] = sameAs(e).map { l in ["id": l.entry.id, "other": element(l.from == e.id ? l.to : l.from)?.name ?? "", "text": l.entry.text, "quote": l.entry.quote] }
      o["ties"] = relations(of: e).map { ["other": brief($0.other), "text": $0.text, "certain": $0.isCertain] as Object }
      o["history"] = rows(timeline(of: e))
      o["ideas"] = rows(ideas(about: e.id))
      o["others"] = live.filter { $0.id != e.id && $0.kind == e.kind }.map { ["id": $0.id, "name": $0.name] }
      out["element"] = o
    }
    return out
  }

  /// Only for names. "Unknown woman" and other descriptions get none.
  private static func initials(_ e: StoryElement) -> String {
    guard e.kind == .person else { return "" }
    let words = e.name.split(separator: " ").filter { $0.first?.isLetter == true }
    guard !words.isEmpty, words.count <= 3, words.allSatisfy({ let c = $0.first!; return c.isUppercase || String(c).uppercased() == String(c).lowercased() }) else { return "" }
    let latin = StoryMerge.hasCapitals(e.name)
    if !latin, words.count > 2 { return "" }
    return latin ? String([words.first!, words.last!].prefix(words.count).map { $0.first! }).uppercased() : String(words[0].first!)
  }
  /// The writer clicked the line at the foot of the page.
  public func openNotice() { if let n = notice { selection = n.element; notice = nil } }
}
