import ATCore
import Foundation

/// Something worth one quiet line.
struct StoryNews: Equatable, Sendable {
  enum Kind: Int, Sendable { case clash, answered, same, new }
  var kind: Kind, text: String, element: String?
}

/// Folds what a model or an agent says into the memory. Pure and deterministic, and the only way in for anything the writer did not do.
/// - "established" needs words that are on the page; without them it is a guess, or nothing.
/// - What the writer wrote, named or decided is never touched, except to note whether and where its quote still stands.
/// - What the writer put aside does not come back, in the same or similar words.
enum StoryMerge {
  static let maxText = 280, maxName = 60

  static func apply(_ change: StoryChange, refs: [String: String] = [:], to memory: StoryMemory, draft: StoryDraft, near: NSRange? = nil,
                    author: String = "claude", now: Date = Date(), roomy: Bool = false) -> (memory: StoryMemory, news: [StoryNews]) {
    var m = memory, ids = refs, news: [StoryNews] = [], proven = Set<String>(), fresh: [String] = [], firsts: [String: StoryEntry] = [:]
    let author = agentName(author)
    var known = Set(m.elements.map(\.id) + m.allEntries.map(\.id) + m.links.map(\.id) + m.events.map(\.id) + m.clashes.map(\.id))
    func newID(_ prefix: String, _ seed: String) -> String {
      var n = 0, id = prefix + StoryText.hash(seed)
      while !known.insert(id).inserted { n += 1; id = prefix + StoryText.hash("\(seed)|\(n)") }
      return id
    }
    func index(_ ref: String?) -> Int? { ref.flatMap { ids[$0] }.flatMap { id in m.elements.firstIndex { $0.id == id && $0.call != .dismissed } } }
    func entry(_ text: String?, _ quote: String?, _ standing: Standing, prefix: String = "", seed: String) -> StoryEntry? {
      guard let text = clean(text, maxText) else { return nil }
      let hit = quote.flatMap { draft.evidence($0, near: near) }
      let s: Standing = standing == .established && hit == nil ? .inferred : standing
      return StoryEntry(id: newID(prefix, "\(seed)|\(s)|\(text)"), standing: s, text: text, quote: hit?.words ?? "",
                        chapter: hit.map { draft.chapter(at: $0.range.location) } ?? near.map { draft.chapter(at: $0.location) } ?? 0, author: author, created: now)
    }

    // Elements
    for e in change.elements.prefix(roomy ? 40 : 12) {
      guard let ref = e.ref, !ref.isEmpty else { continue }
      let hit = e.quote.flatMap { draft.evidence($0, near: near) }
      if let i = index(ref) {
        describe(&m, i, e, hit: hit != nil, draft: draft, newID: newID, author: author, now: now, news: &news)
        continue
      }
      guard ids[ref] == nil, let kind = e.kind.flatMap(StoryElement.Kind.init(rawValue:)), let name = clean(e.name, maxName) else { continue }
      if m.elements.contains(where: { $0.call == .dismissed && $0.mergedInto == nil && isSame($0, kind, name, change.notes.filter { $0.about == ref }.compactMap(\.quote), draft) }) { continue }
      if let i = m.elements.firstIndex(where: { x in x.call != .dismissed && (StoryText.fold(x.name) == StoryText.fold(name)
        || x.aliases.contains { StoryText.fold($0) == StoryText.fold(name) && isProper($0, draft) }) }) {
        ids[ref] = m.elements[i].id
        describe(&m, i, e, hit: hit != nil, draft: draft, newID: newID, author: author, now: now, news: &news)
        continue
      }
      let id = newID("", "\(kind)|\(name)")
      ids[ref] = id; fresh.append(id)
      if hit != nil { proven.insert(id) }
      m.elements.append(StoryElement(id: id, kind: kind, name: name, aliases: [], line: hit == nil ? "" : clean(e.line, 140) ?? ""))
      m.elements[m.elements.count - 1].aliases = aliases(e.aliases, for: m.elements.count - 1, m, draft)
      if hit != nil, let first = entry(e.line, e.quote, .established, seed: id) { firsts[id] = first }
    }

    // Answers first, so that a note with the same words does not take their place.
    for a in change.answers.prefix(20) {
      guard let id = a.ref.flatMap({ ids[$0] }), let old = m.allEntries.first(where: { $0.id == id }), old.call != .dismissed, old.standing != .established else { continue }
      guard let new = entry(a.text, a.quote, .established, seed: id), new.standing == .established || old.standing == .open else { continue }
      if answer(&m, old, with: new, &known), new.standing == .established { news.append(StoryNews(kind: .answered, text: old.text, element: owner(m, id))) }
    }
    for n in change.notes.prefix(roomy ? 200 : 60) {
      guard let i = index(n.about), let s = n.standing.flatMap(Standing.init(rawValue:)), s != .possible else { continue }
      guard let new = entry(n.text, n.quote, s, prefix: n.look == true ? "look-" : "", seed: m.elements[i].id) else { continue }
      insert(new, into: &m, element: i, &known)
      if new.standing == .established { proven.insert(m.elements[i].id) }
    }
    for l in change.links.prefix(roomy ? 60 : 20) {
      guard let a = index(l.from), let b = index(l.to), a != b, let s = l.standing.flatMap(Standing.init(rawValue:)), s == .established || s == .inferred else { continue }
      let from = m.elements[a].id, to = m.elements[b].id
      guard let new = entry(l.text, l.quote, s, seed: from + to) else { continue }
      let between = m.links.filter { Set([$0.from, $0.to]) == Set([from, to]) }.map(\.entry)
      guard case .new = weigh(new, against: between, rejected: m.elements[a].entries + m.elements[b].entries) else { continue }
      m.links.append(StoryLink(id: new.id, from: from, to: to, entry: new))
    }
    for v in change.events.prefix(roomy ? 80 : 20) {
      guard let new = entry(v.text, v.quote, .established, seed: "event"), new.standing == .established else { continue }
      switch weigh(new, against: m.events.map(\.entry), rejected: []) {
      case .new:
        let when = clean(v.when, 60).flatMap { draft.find($0) == nil ? nil : $0 } ?? ""
        var seen = Set<String>()
        let who = (v.who ?? []).prefix(12).compactMap { index($0).map { m.elements[$0].id } }.filter { seen.insert($0).inserted }
        m.events.append(StoryEvent(id: new.id, when: when, who: who, entry: new))
      case .moved(let id): m.edit(id) { $0.quote = new.quote; $0.onPage = true; $0.chapter = new.chapter }
      default: break
      }
    }
    for q in change.questions.prefix(8) { if let new = entry(q.text, q.quote, .open, seed: "thread") { insert(new, into: &m, element: nil, &known) } }

    // Perhaps two elements are one. Only the writer joins them.
    for s in change.same.prefix(4) {
      guard let a = index(s.one), let b = index(s.other), a != b, m.elements[a].kind == m.elements[b].kind, let new = entry(s.text, s.quote, .inferred, prefix: "same-", seed: m.elements[a].id + m.elements[b].id), !new.quote.isEmpty else { continue }
      let pair = Set([m.elements[a].id, m.elements[b].id])
      if m.links.contains(where: { $0.entry.isSame && Set([$0.from, $0.to]) == pair }) { continue }
      m.links.append(StoryLink(id: new.id, from: m.elements[a].id, to: m.elements[b].id, entry: new))
      news.append(StoryNews(kind: .same, text: m.elements[a].name, element: m.elements[a].id))
    }
    for c in change.clashes.prefix(6) {
      guard let text = clean(c.text, maxText), let a = c.first.flatMap({ draft.evidence($0) }), let b = c.second.flatMap({ draft.evidence($0, near: near) }),
            NSIntersectionRange(a.range, b.range).length == 0, a.words != b.words else { continue }
      let pair = [a, b].sorted { $0.range.location < $1.range.location }.map(\.words)
      func overlaps(_ x: String, _ y: String) -> Bool { let p = StoryText.fold(x), q = StoryText.fold(y); return p.contains(q) || q.contains(p) }
      if m.clashes.contains(where: { (overlaps($0.first, pair[0]) && overlaps($0.second, pair[1])) || StoryText.likeness($0.text, text) > 0.6 }) { continue }
      m.clashes.append(StoryClash(id: newID("clash-", pair.joined(separator: "|")), text: text, first: pair[0], second: pair[1]))
      news.append(StoryNews(kind: .clash, text: text, element: nil))
    }

    // A card needs words on the page and something to say. The line that introduces it will do when there is nothing more.
    for (i, e) in m.elements.enumerated() { if let first = firsts[e.id], !e.entries.contains(where: { $0.standing == .established }) { m.elements[i].entries.insert(first, at: 0) } }
    let gone = Set(fresh.filter { id in !proven.contains(id) || !m.elements.contains { $0.id == id && !$0.entries.isEmpty } && !m.links.contains { $0.from == id || $0.to == id } && !m.events.contains { $0.who.contains(id) } })
    if !gone.isEmpty {
      m.elements.removeAll { gone.contains($0.id) }
      m.links.removeAll { gone.contains($0.from) || gone.contains($0.to) }
      for i in m.events.indices { m.events[i].who.removeAll(where: gone.contains) }
    }
    news += fresh.filter { !gone.contains($0) }.compactMap { id in m.elements.first { $0.id == id }.map { StoryNews(kind: .new, text: $0.name, element: id) } }
    return (m, news.sorted { $0.kind.rawValue < $1.kind.rawValue })
  }

  /// Checks every quote against the draft: marks entries whose words left the page, and brings them back when the words return.
  static func recheck(_ memory: StoryMemory, draft: StoryDraft) -> StoryMemory {
    var m = memory
    m.editEvery { e in
      guard !e.quote.isEmpty else { return }
      let home = draft.chapters.indices.contains(e.chapter) ? draft.chapters[e.chapter].range : nil
      if let hit = draft.find(e.quote, near: home) { e.onPage = true; e.chapter = draft.chapter(at: hit.range.location) } else { e.onPage = false }
    }
    return m
  }

  /// What the mentor or an asked-for idea adds. Its own calls, so a reader can never slip in possibilities.
  static func advise(_ c: StoryChange, to memory: StoryMemory, draft: StoryDraft, author: String, now: Date) -> StoryMemory {
    let refs = StoryChange()
    var only = refs; only.clashes = c.clashes
    var m = apply(only, to: memory, draft: draft, author: author, now: now).memory
    m.threads.removeAll { ($0.isWorking || $0.isMentorQuestion) && !$0.isOwned }
    var known = Set(m.allEntries.map(\.id))
    for w in c.working.prefix(2) {
      guard let text = clean(w.text, maxText), let hit = w.quote.flatMap({ draft.evidence($0) }) else { continue }
      let e = StoryEntry(id: "works-" + StoryText.hash(text), standing: .inferred, text: text, quote: hit.words, chapter: draft.chapter(at: hit.range.location), author: agentName(author), created: now)
      insert(e, into: &m, element: nil, &known)
    }
    if let q = c.questions.first, let text = clean(q.text, maxText) {
      let hit = q.quote.flatMap { draft.evidence($0) }
      insert(StoryEntry(id: "ask-" + StoryText.hash(text), standing: .open, text: text, quote: hit?.words ?? "", chapter: hit.map { draft.chapter(at: $0.range.location) } ?? 0, author: agentName(author), created: now), into: &m, element: nil, &known)
    }
    return m
  }
  static func imagine(_ c: StoryChange, about element: String?, to memory: StoryMemory, draft: StoryDraft, author: String, now: Date) -> StoryMemory {
    var m = memory, known = Set(m.allEntries.map(\.id))
    let i = element.flatMap { id in m.elements.firstIndex { $0.id == id && $0.call != .dismissed } }
    if element != nil, i == nil { return m }
    for idea in c.ideas.prefix(3) {
      guard let text = clean(idea.text, maxText) else { continue }
      let hit = idea.quote.flatMap { draft.evidence($0) }
      insert(StoryEntry(id: "idea-" + StoryText.hash((element ?? "") + text), standing: .possible, text: text, quote: hit?.words ?? "", chapter: hit.map { draft.chapter(at: $0.range.location) } ?? 0, author: agentName(author), created: now), into: &m, element: i, &known)
    }
    return m
  }

  // MARK: Entries

  enum Weight: Equatable { case new, known, rejected, moved(String), proves(String) }
  /// Is this statement new here? `rejected` is more to look through for what the writer put aside.
  static func weigh(_ e: StoryEntry, against list: [StoryEntry], rejected: [StoryEntry]) -> Weight {
    func sameWords(_ x: StoryEntry) -> Bool {
      guard !e.quote.isEmpty, !x.quote.isEmpty else { return false }
      let a = StoryText.fold(e.quote), b = StoryText.fold(x.quote)
      return a.contains(b) || b.contains(a)
    }
    for x in list + rejected where x.call == .dismissed && !x.isLine {
      let like = StoryText.likeness(x.text, e.text), quote = sameWords(x)
      if e.standing == .established, x.standing != .established, !quote { continue }      // the writer has since written it
      if like >= 0.6 || (quote && x.standing == e.standing && like >= 0.2) || (quote && like >= 0.4) { return .rejected }
    }
    var proves: String?
    for x in list where x.call != .dismissed && !x.isLine {
      let like = StoryText.likeness(x.text, e.text)
      guard like > 0.84 || (sameWords(x) && like >= 0.5) || (e.standing == .open && x.standing == .open && like >= 0.65) else { continue }
      if x.standing == .possible, e.standing != .possible { continue }
      if x.standing == .inferred, e.standing == .established { proves = x.id; continue }
      if !x.onPage, !e.quote.isEmpty { return .moved(x.id) }
      return .known
    }
    return proves.map { .proves($0) } ?? .new
  }

  @discardableResult
  static func insert(_ e: StoryEntry, into m: inout StoryMemory, element i: Int?, _ known: inout Set<String>) -> Bool {
    let list = i.map { m.elements[$0].entries } ?? m.threads
    // A question may have been asked, or put aside, in another place.
    let around = e.standing == .open ? m.elements.flatMap(\.entries).filter { $0.standing == .open } + m.threads
      : list + (i.map { i in m.links.filter { $0.from == m.elements[i].id || $0.to == m.elements[i].id }.map(\.entry).filter { $0.call == .dismissed } + m.threads.filter { $0.call == .dismissed } } ?? [])
    switch weigh(e, against: around, rejected: []) {
    case .new:
      if let i { m.elements[i].entries.append(e) } else { m.threads.append(e) }
      return true
    case .moved(let id): m.edit(id) { $0.quote = e.quote; $0.onPage = true; $0.chapter = e.chapter }; return false
    case .proves(let id): return m.allEntries.first { $0.id == id }.map { answer(&m, $0, with: e, &known) } ?? false
    case .known, .rejected: return false
    }
  }

  /// Puts an answer beside its question, or proof beside its guess. The old entry stays as it was.
  static func answer(_ m: inout StoryMemory, _ old: StoryEntry, with new: StoryEntry, _ known: inout Set<String>) -> Bool {
    let earlier = m.allEntries.filter { $0.answers == old.id }
    guard case .new = weigh(new, against: earlier, rejected: []) else { return false }
    var e = new, n = 1
    while known.contains("\(old.id).a\(n)") { n += 1 }
    e.id = "\(old.id).a\(n)"; known.insert(e.id)
    if let i = m.elements.firstIndex(where: { $0.entries.contains { $0.id == old.id } }) {
      m.elements[i].entries.removeAll { $0.standing == e.standing && !$0.isOwned && $0.text == e.text }
      m.elements[i].entries.append(e)
    } else if let l = m.links.first(where: { $0.entry.id == old.id }) { m.links.append(StoryLink(id: e.id, from: l.from, to: l.to, entry: e)) }
    else { m.threads.append(e) }
    return true
  }
  private static func owner(_ m: StoryMemory, _ entry: String) -> String? { m.elements.first { $0.entries.contains { $0.id == entry } }?.id }

  // MARK: Names

  /// A known element is described anew, or gets its name.
  private static func describe(_ m: inout StoryMemory, _ i: Int, _ e: StoryChange.Element, hit: Bool, draft: StoryDraft,
                               newID: (String, String) -> String, author: String, now: Date, news: inout [StoryNews]) {
    if hit, m.elements[i].writersLine == nil, let line = clean(e.line, 140) { m.elements[i].line = line }
    let old = m.elements[i].name
    if let name = clean(e.name, maxName), StoryText.fold(name) != StoryText.fold(old), let words = draft.find(name)?.words {
      let other = m.elements.indices.first { $0 != i && m.elements[$0].call != .dismissed && ([m.elements[$0].name] + m.elements[$0].aliases).contains { StoryText.fold($0) == StoryText.fold(name) } }
      if let other {
        let pair = Set([m.elements[i].id, m.elements[other].id])
        if hit, m.elements[i].kind == m.elements[other].kind, let q = e.quote.flatMap({ draft.evidence($0) }), !m.links.contains(where: { $0.entry.isSame && Set([$0.from, $0.to]) == pair }) {
          let s = StoryEntry(id: newID("same-", pair.sorted().joined()), standing: .inferred, text: "\(old), \(m.elements[other].name)", quote: q.words, chapter: draft.chapter(at: q.range.location), author: author, created: now)
          m.links.append(StoryLink(id: s.id, from: m.elements[i].id, to: m.elements[other].id, entry: s))
          news.append(StoryNews(kind: .same, text: old, element: m.elements[i].id))
        }
      } else if hit, !m.elements[i].nameIsWriters, isProper(words, draft), !(hasCapitals(old) && isProper(old, draft)) {
        m.elements[i].name = words; m.elements[i].aliases.append(old)      // the unknown woman turns out to be Mira
      } else { m.elements[i].aliases += aliases([words], for: i, m, draft) }
    }
    m.elements[i].aliases += aliases(e.aliases, for: i, m, draft)
  }

  // In scripts without capitals a name cannot be told from a description, so there the quote alone decides.
  /// A name as opposed to a description. "The woman" also occurs as "the woman"; "Mira" never as "mira". Scripts without capitals: anything on the page counts.
  static func hasCapitals(_ s: String) -> Bool { s.lowercased() != s.uppercased() }
  static func isProper(_ name: String, _ draft: StoryDraft) -> Bool {
    guard draft.find(name) != nil, let c = name.first else { return false }
    if !hasCapitals(name) { return true }
    guard c.isUppercase else { return false }
    let small = c.lowercased() + name.dropFirst(), lower = name.lowercased()
    return draft.find(small) == nil && (lower == small || draft.find(lower) == nil)
  }
  private static let pronouns: Set<String> = ["i", "me", "my", "he", "him", "his", "she", "her", "hers", "it", "its", "they", "them", "their", "we", "us", "our", "you", "your", "who", "someone", "somebody", "nobody",
    "er", "sie", "es", "ihn", "ihm", "ihr", "ich", "du", "wir", "il", "elle", "lui", "ils", "elles", "je", "tu", "él", "ella", "ellos", "yo", "io", "lei", "он", "она", "они", "я", "वह", "वो", "उसे", "उसने", "मैं", "他", "她", "它", "我", "你", "彼", "彼女", "私", "그", "그녀", "나"]
  private static func aliases(_ given: [String]?, for i: Int, _ m: StoryMemory, _ draft: StoryDraft) -> [String] {
    var taken = Set(m.elements.filter { $0.call != .dismissed }.flatMap { [$0.name] + $0.aliases }.map(StoryText.fold)), out: [String] = []
    for a in (given ?? []).prefix(8) where m.elements[i].aliases.count + out.count < 12 {
      guard let a = clean(a, maxName) else { continue }
      let f = StoryText.fold(a)
      if f.isEmpty || pronouns.contains(f) || taken.contains(f) || draft.find(a) == nil { continue }
      if ["a ", "an ", "eine ", "ein ", "un ", "une ", "una "].contains(where: f.hasPrefix) { continue }      // "a woman" could be anyone
      taken.insert(f); out.append(a)
    }
    return out
  }

  /// Is a new card really one the writer put aside, under a slightly different name?
  private static func isSame(_ old: StoryElement, _ kind: StoryElement.Kind, _ name: String, _ quotes: [String], _ draft: StoryDraft) -> Bool {
    guard old.kind == kind else { return false }
    let names = ([old.name] + old.aliases)
    if names.contains(where: { StoryText.likeness($0, name) >= 0.5 }) { return true }
    let new = StoryText.tokens(name)
    if names.contains(where: { let t = StoryText.tokens($0); return !t.isEmpty && !new.isEmpty && (t.isSubset(of: new) || new.isSubset(of: t)) }) { return true }
    // Or the very same words under another name.
    let had = old.entries.map { StoryText.fold($0.quote) }.filter { !$0.isEmpty }, has = quotes.map(StoryText.fold).filter { !$0.isEmpty }
    return !has.isEmpty && !isProper(name, draft) && has.allSatisfy { q in had.contains { $0.contains(q) || q.contains($0) } }
  }

  /// One line of plain text, or nil. Too long means something went wrong, so it is not cut but refused.
  static func clean(_ s: String?, _ limit: Int) -> String? {
    guard let s else { return nil }
    let bad = CharacterSet.controlCharacters.subtracting(.whitespacesAndNewlines)
    let t = String(String.UnicodeScalarView(s.unicodeScalars.filter { !bad.contains($0) || $0.value == 0x200C || $0.value == 0x200D }))
      .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    return t.count <= limit && t.contains(where: { $0.isLetter || $0.isNumber }) ? t : nil
  }
  /// Nobody but the writer may sign as the writer.
  static func agentName(_ s: String) -> String { let t = clean(s, 60) ?? ""; return t.isEmpty || StoryText.fold(t) == StoryEntry.writer ? "agent" : t }
}

extension StoryEntry { var isSame: Bool { id.hasPrefix("same-") } }
