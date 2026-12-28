import ATCore
import Foundation

/// What agents may do with the story: read it, and suggest. They cannot establish, confirm or dismiss.
extension StoryModel {
  /// The app's AgentHost hands `get_story` and `suggest_for_story` here.
  public func handle(method: String, params: [String: Any], agent: String) throws -> [String: Any] {
    switch method {
    case "get_story": return getStory()
    case "suggest_for_story": return try suggest(params, agent: agent)
    default: throw ATError("The story has no method \(method).")
    }
  }

  public func getStory() -> [String: Any] {
    let m = memory, live = m.elements.filter { $0.call != .dismissed }, shown = Set(live.map(\.id))
    func entry(_ e: StoryEntry) -> [String: Any] {
      var o: [String: Any] = ["id": e.id, "standing": e.standing.rawValue, "text": e.text, "chapter": e.chapter, "writer": e.isWriters ? "wrote" : e.call.rawValue, "on_page": e.onPage, "author": e.author]
      if !e.quote.isEmpty { o["quote"] = e.quote }
      if let a = e.answers { o["answers"] = a }
      return o
    }
    func list(_ e: [StoryEntry]) -> [[String: Any]] { ordered(e).filter { $0.call != .dismissed && !$0.isLine }.map(entry) }
    return [
      "elements": live.map { ["id": $0.id, "kind": $0.kind.rawValue, "name": $0.name, "aliases": $0.aliases, "line": $0.shownLine, "kept": $0.isKept, "entries": list($0.entries)] as [String: Any] },
      "links": m.links.filter { $0.entry.call != .dismissed && shown.contains($0.from) && shown.contains($0.to) }.map { ["from": $0.from, "to": $0.to].merging(entry($0.entry)) { a, _ in a } },
      "events": sortedEvents.map { ["when": $0.when, "who": $0.who.filter(shown.contains)].merging(entry($0.entry)) { a, _ in a } },
      "threads": list(m.threads),
      "clashes": liveClashes.map { ["id": $0.id, "text": $0.text, "first": $0.first, "second": $0.second] },
      "put_aside": m.elements.filter { $0.call == .dismissed && $0.mergedInto == nil }.map(\.name) + m.allEntries.filter { $0.call == .dismissed }.map(\.text),
      "unread_words": unreadWords,
    ]
  }

  private func suggest(_ p: [String: Any], agent: String) throws -> [String: Any] {
    let who = StoryMerge.agentName(agent)
    guard let standing = (p["standing"] as? String).flatMap(Standing.init(rawValue:)) else { throw ATError("Give \"standing\": inferred, open or possible.") }
    guard standing != .established else { throw ATError("Only the writer's own words establish something. Suggest it as inferred, open or possible.") }
    guard let text = StoryMerge.clean(p["text"] as? String, StoryMerge.maxText) else { throw ATError("Give \"text\": one plain sentence, at most \(StoryMerge.maxText) characters.") }
    guard memory.allEntries.filter({ $0.author == who && !$0.isOwned }).count < 30 else { throw ATError("The writer has 30 of your suggestions waiting. Wait until some are decided.") }
    var quote = ""
    if let q = p["quote"] as? String, !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      guard let hit = draft.find(q) else { throw ATError("These words are not in the draft: “\(q.prefix(80))”. Copy them exactly from read_draft, or leave out \"quote\".") }
      quote = hit.words
    }
    var m = memory, target: Int?, isNew = false
    func match(_ s: String) -> Int? {
      m.elements.firstIndex { $0.id == s && $0.mergedInto == nil } ?? m.elements.firstIndex { $0.call != .dismissed && ([$0.name] + $0.aliases).contains { StoryText.fold($0) == StoryText.fold(s) } }
        ?? m.elements.firstIndex { $0.mergedInto == nil && StoryText.fold($0.name) == StoryText.fold(s) }
    }
    if let e = p["element"] as? String, !e.isEmpty {
      guard let i = match(e) else { throw ATError("There is no element “\(e.prefix(60))”. Use an id from get_story, or leave out \"element\" and give \"kind\" and \"name\" to suggest a new one.") }
      target = i
    } else if let n = p["name"] as? String, !n.isEmpty {
      guard let name = StoryMerge.clean(n, StoryMerge.maxName) else { throw ATError("\"name\" must be a short name of at most \(StoryMerge.maxName) characters.") }
      guard let kind = (p["kind"] as? String).flatMap(StoryElement.Kind.init(rawValue:)) else { throw ATError("A new element needs \"kind\": person, place, thing or idea.") }
      if let i = match(name) { target = i } else {
        if m.elements.contains(where: { $0.call == .dismissed && $0.mergedInto == nil && $0.kind == kind && StoryText.likeness($0.name, name) >= 0.5 }) { throw ATError("The writer has put “\(name)” aside.") }
        m.elements.append(StoryElement(kind: kind, name: name)); target = m.elements.count - 1; isNew = true
      }
    }
    if let i = target, m.elements[i].call == .dismissed { throw ATError("The writer has put “\(m.elements[i].name)” aside.") }
    let e = StoryEntry(standing: standing, text: text, quote: quote, chapter: draft.find(quote).map { draft.chapter(at: $0.range.location) } ?? 0, author: who)
    var known = Set(m.allEntries.map(\.id))
    guard StoryMerge.insert(e, into: &m, element: target, &known) else { throw ATError("The story already has this, or the writer has put it aside. See get_story.") }
    set(m)
    var out: [String: Any] = ["entry_id": e.id]
    if let i = target { out["element_id"] = m.elements[i].id; out["new_element"] = isNew }
    return out
  }

  // MARK: Order of the draft

  /// In the order of the draft; what has no place on the page comes after what was known when it was written down.
  func ordered(_ list: [StoryEntry]) -> [StoryEntry] {
    var last = -1, key: [String: Int] = [:]
    for e in list { if let p = places[e.id] { key[e.id] = p; last = max(last, p) } else { key[e.id] = last } }
    return list.enumerated().sorted { (key[$0.element.id]!, $0.offset) < (key[$1.element.id]!, $1.offset) }.map(\.element)
  }
  var sortedEvents: [StoryEvent] {
    let by = Dictionary(memory.events.map { ($0.entry.id, $0) }) { a, _ in a }
    return ordered(memory.events.map(\.entry)).filter { $0.call != .dismissed && ($0.onPage || $0.isOwned) }.compactMap { by[$0.id] }
  }
}
