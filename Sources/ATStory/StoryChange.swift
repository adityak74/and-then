import ATCore
import Foundation

/// What a model says has changed. Untrusted: every field may be missing, wrong or hostile. `StoryMerge` decides what comes of it.
struct StoryChange: Decodable {
  struct Element: Decodable { var ref: String?, kind: String?, name: String?, aliases: [String]?, line: String?, quote: String? }
  struct Note: Decodable { var about: String?, standing: String?, text: String?, quote: String?, look: Bool? }
  struct Link: Decodable { var from: String?, to: String?, standing: String?, text: String?, quote: String? }
  struct Event: Decodable { var text: String?, when: String?, who: [String]?, quote: String? }
  struct Question: Decodable { var text: String?, quote: String? }
  struct Answer: Decodable { var ref: String?, text: String?, quote: String? }
  struct Same: Decodable { var one: String?, other: String?, text: String?, quote: String? }
  struct Clash: Decodable { var text: String?, first: String?, second: String? }
  var elements: [Element] = [], notes: [Note] = [], links: [Link] = [], events: [Event] = [], questions: [Question] = []
  var answers: [Answer] = [], same: [Same] = [], clashes: [Clash] = [], working: [Question] = [], ideas: [Question] = []

  private enum Key: String, CodingKey { case elements, notes, links, events, questions, answers, same, clashes, working, ideas }
  private struct Maybe<T: Decodable>: Decodable { var value: T?; init(from d: Decoder) { value = try? T(from: d) } }
  init() {}
  init(from d: Decoder) throws {
    let c = try d.container(keyedBy: Key.self)
    func list<T: Decodable>(_ k: Key) -> [T] { ((try? c.decodeIfPresent([Maybe<T>].self, forKey: k)) ?? nil)?.compactMap(\.value) ?? [] }
    elements = list(.elements); notes = list(.notes); links = list(.links); events = list(.events); questions = list(.questions)
    answers = list(.answers); same = list(.same); clashes = list(.clashes); working = list(.working); ideas = list(.ideas)
  }
}

/// The memory in few words, with short names a model can refer to: e1 for elements, q1 for questions, g1 for guesses.
struct StoryDigest {
  var text = "", ids: [String: String] = [:]

  /// Elements that `passage` mentions are given in full with their quotes, the rest in a line each.
  init(_ m: StoryMemory, passage: String, chapter: Int, limit: Int = 9000) {
    var q = 0, g = 0
    let answered = Set(m.allEntries.filter(\.isCanon).compactMap(\.answers))
    let words = " " + StoryText.fold(passage) + " ", pairs = StoryText.tokens(passage)
    func near(_ e: StoryElement) -> Bool {
      ([e.name] + e.aliases).contains { n in
        let f = StoryText.fold(n), t = StoryText.tokens(n)
        return !f.isEmpty && (words.contains(" \(f) ") || (f.unicodeScalars.contains { StoryText.unspaced($0.value) } && !t.isEmpty && t.isSubset(of: pairs)))
      } || e.entries.contains { $0.chapter >= chapter - 1 && $0.onPage }
    }
    func say(_ e: StoryEntry, quotes: Bool) -> String? {
      guard !e.isLine, !e.isWorking, e.onPage || e.isOwned, !answered.contains(e.id) else { return nil }
      if e.call == .dismissed || e.standing == .possible && e.call != .confirmed { return nil }
      if e.standing == .open { q += 1; ids["q\(q)"] = e.id; return "question q\(q): \(e.text)" }
      if e.isCanon { return "fact: \(e.text)" + (quotes && !e.quote.isEmpty ? " [\(e.quote)]" : "") }
      g += 1; ids["g\(g)"] = e.id; return "guess g\(g): \(e.text)"
    }
    var lines: [String] = [], brief: [String] = [], aside: [String] = [], n = 0, used = 0, name: [String: String] = [:]
    let live = m.elements.filter { $0.call != .dismissed }
    for e in live { n += 1; ids["e\(n)"] = e.id; name[e.id] = "e\(n)" }
    for e in live {
      let also = e.aliases.isEmpty ? "" : " (also: \(e.aliases.prefix(6).joined(separator: ", ")))"
      let head = "\(name[e.id]!) \(e.kind.rawValue): \(e.name)\(also). \(e.shownLine)"
      let full = near(e) && used < limit
      let some = full ? e.entries.suffix(14) : e.entries.filter { $0.standing == .open }.suffix(2)
      let block = ([head] + some.compactMap { say($0, quotes: full) }.map { "  " + $0 }).joined(separator: "\n")
      used += block.utf8.count
      if full { lines.append(block) } else { brief.append(block) }
      let no = e.entries.filter { $0.call == .dismissed }.suffix(6).map { "about \(name[e.id]!): \($0.text)" }
      aside += no
    }
    lines += brief
    for l in m.links.suffix(40) where l.entry.call != .dismissed {
      guard let a = name[l.from], let b = name[l.to], let s = say(l.entry, quotes: false) else { continue }
      lines.append("between \(a) and \(b), \(s)")
    }
    let events = m.events.filter { $0.entry.holds }.suffix(12).map { "- \($0.entry.text)" }
    if !events.isEmpty { lines.append("Lately:\n" + events.joined(separator: "\n")) }
    lines += m.threads.suffix(20).compactMap { say($0, quotes: false) }
    aside = m.elements.filter { $0.call == .dismissed && $0.mergedInto == nil }.map(\.name) + aside + (m.threads + m.links.map(\.entry)).filter { $0.call == .dismissed }.suffix(12).map(\.text)
    if !aside.isEmpty { lines.append("The writer put these aside. Never bring them back in any words:\n" + aside.map { "- \($0)" }.joined(separator: "\n")) }
    text = lines.joined(separator: "\n")
  }
}

extension StoryMemory {
  var allEntries: [StoryEntry] { elements.flatMap(\.entries) + links.map(\.entry) + events.map(\.entry) + threads }
  /// Runs `change` on the entry with this id, wherever it is.
  @discardableResult mutating func edit(_ id: String, _ change: (inout StoryEntry) -> Void) -> Bool {
    for i in elements.indices { if let j = elements[i].entries.firstIndex(where: { $0.id == id }) { change(&elements[i].entries[j]); return true } }
    if let i = threads.firstIndex(where: { $0.id == id }) { change(&threads[i]); return true }
    if let i = links.firstIndex(where: { $0.id == id || $0.entry.id == id }) { change(&links[i].entry); return true }
    if let i = events.firstIndex(where: { $0.id == id || $0.entry.id == id }) { change(&events[i].entry); return true }
    return false
  }
  mutating func editEvery(_ change: (inout StoryEntry) -> Void) {
    for i in elements.indices { for j in elements[i].entries.indices { change(&elements[i].entries[j]) } }
    for i in threads.indices { change(&threads[i]) }
    for i in links.indices { change(&links[i].entry) }
    for i in events.indices { change(&events[i].entry) }
  }
}
