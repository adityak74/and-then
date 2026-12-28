import Foundation

/// Rules about a story's memory that sync, storage and the reader share. Pure and deterministic.
///
/// `StoryEntry` has no field for what an entry is *for*, so its id says it:
/// `look-…` how somebody looks, `works-…` what is working, `ask-…` the mentor's question, `line-<element>` a description
/// the writer wrote, `same-…` (links) perhaps the same person, `<entry>.a1` an answer to that question, or proof of that guess.
public extension StoryEntry {
  static let writer = "you"
  var isWriters: Bool { author == Self.writer }
  /// Something the writer wrote or decided about. Nothing but the writer changes it.
  var isOwned: Bool { isWriters || call != .none }
  /// Part of the story: the page says it, or the writer does.
  var isCanon: Bool { call != .dismissed && (standing == .established || call == .confirmed || (isWriters && standing != .open && standing != .possible)) }
  /// Canon that still holds after edits: the words are there, or the writer stands behind it without them.
  var holds: Bool { isCanon && (onPage || isOwned) }
  var isLook: Bool { id.hasPrefix("look-") }
  var isWorking: Bool { id.hasPrefix("works-") }
  var isMentorQuestion: Bool { id.hasPrefix("ask-") }
  var isLine: Bool { id.hasPrefix("line-") }
  /// The question or guess this entry settles.
  var answers: String? { id.range(of: ".a", options: .backwards).map { String(id[..<$0.lowerBound]) } }
}

public extension StoryElement {
  private static let mark = "merged:"
  /// An element the writer merged into another leaves this marker, so another device cannot bring it back.
  var mergedInto: String? {
    get { call == .dismissed && line.hasPrefix(Self.mark) ? String(line.dropFirst(Self.mark.count)) : nil }
    set { if let newValue { call = .dismissed; line = Self.mark + newValue } }
  }
  var writersLine: StoryEntry? { entries.first { $0.isLine } }
  var shownLine: String { writersLine?.text ?? (mergedInto == nil ? line : "") }
  /// The history to show: without the description, which stands under the name.
  var history: [StoryEntry] { entries.filter { !$0.isLine } }
}

public enum StoryText {
  public static func unspaced(_ v: UInt32) -> Bool {
    (0x0E00...0x0EFF).contains(v) || (0x1000...0x109F).contains(v) || (0x1780...0x17FF).contains(v) || (0x2E80...0x2FDF).contains(v)
      || (0x3040...0x30FF).contains(v) || (0x3400...0x9FFF).contains(v) || (0xF900...0xFAFF).contains(v) || (0x20000...0x323AF).contains(v)
  }
  /// Lower-case words with everything else removed.
  public static func words(_ s: String) -> [String] {
    var out: [String] = [], word = String.UnicodeScalarView()
    func isWord(_ c: Unicode.Scalar) -> Bool {
      switch c.properties.generalCategory {
      case .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber: return true
      default: return c.properties.isAlphabetic
      }
    }
    for c in s.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars {
      if isWord(c) { word.append(c) } else if !word.isEmpty { out.append(String(word)); word = .init() }
    }
    if !word.isEmpty { out.append(String(word)) }
    return out
  }
  public static func fold(_ s: String) -> String { words(s).joined(separator: " ") }
  /// Words, or pairs of characters in scripts without spaces. Lone letters such as the s of "Aditya's" say nothing.
  public static func tokens(_ s: String) -> Set<String> {
    var out = Set<String>()
    for w in words(s) {
      let u = Array(w.unicodeScalars)
      if u.contains(where: { unspaced($0.value) }) {
        if u.count == 1 { out.insert(w) } else { for i in 1..<u.count { out.insert("\(u[i - 1])\(u[i])") } }
      } else if u.count > 1 || u[0].value > 0x24F || u[0].properties.numericType != nil { out.insert(w) }
    }
    return out
  }
  /// 0...1: how many words two statements share.
  public static func likeness(_ a: String, _ b: String) -> Double {
    if fold(a) == fold(b) { return 1 }
    let x = tokens(a), y = tokens(b), n = x.union(y).count
    return n == 0 ? 0 : Double(x.intersection(y).count) / Double(n)
  }
  public static func hash(_ s: String) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    return String(h, radix: 36)
  }
}

public extension StoryMemory {
  // MARK: Merging two elements

  /// Moves everything about `id` to `target` and leaves a marker behind.
  mutating func absorb(_ id: String, into target: String) {
    guard id != target, let i = elements.firstIndex(where: { $0.id == id }), let t = elements.firstIndex(where: { $0.id == target }), elements[t].mergedInto == nil else { return }
    let old = elements[i]
    let taken = Set(([elements[t].name] + elements[t].aliases).map(StoryText.fold))
    elements[t].aliases += ([old.name] + old.aliases).filter { !$0.isEmpty && !taken.contains(StoryText.fold($0)) }
    for e in old.entries where !e.isLine {
      // The same statement twice becomes one; if the writer decided about either, that one stays.
      if let j = elements[t].entries.firstIndex(where: { $0.id == e.id || (StoryText.fold($0.text) == StoryText.fold(e.text) && $0.standing == e.standing) }) {
        if e.isOwned && !elements[t].entries[j].isOwned { elements[t].entries[j] = e }
      } else { elements[t].entries.append(e) }
    }
    elements[t].entries = Self.oldestFirst(elements[t].entries)
    if old.call == .confirmed, elements[t].call == .none { elements[t].call = .confirmed }
    elements[i].entries = []; elements[i].mergedInto = target
    redirect()
  }
  private static func oldestFirst(_ e: [StoryEntry]) -> [StoryEntry] {
    e.enumerated().sorted { ($0.element.created, $0.offset) < ($1.element.created, $1.offset) }.map(\.element)
  }
  /// Points links and events at the elements that took over, and drops links from a thing to itself.
  private mutating func redirect() {
    let to = Dictionary(elements.compactMap { e in e.mergedInto.map { (e.id, $0) } }) { a, _ in a }
    guard !to.isEmpty else { return }
    func end(_ id: String) -> String { var x = id; for _ in 0..<20 { guard let n = to[x] else { break }; x = n }; return x }
    for i in links.indices { links[i].from = end(links[i].from); links[i].to = end(links[i].to) }
    links.removeAll { $0.from == $0.to }
    for i in events.indices { var seen = Set<String>(); events[i].who = events[i].who.map(end).filter { seen.insert($0).inserted } }
  }

  // MARK: Two devices

  /// What the writer decided, by id. Kept from the last sync, it shows which side changed its mind since.
  var decisions: [String: String] {
    var out: [String: String] = [:]
    func add(_ e: StoryEntry) { out[e.id] = Self.decision(e) }
    for e in elements { out[e.id] = Self.decision(e); out[e.id + "#name"] = Self.naming(e); e.entries.forEach(add) }
    links.forEach { add($0.entry) }; events.forEach { add($0.entry) }; threads.forEach(add)
    for c in clashes { out[c.id] = c.call == .none ? "" : c.call.rawValue }
    return out.filter { !$0.value.isEmpty }
  }
  private static func decision(_ e: StoryEntry) -> String { e.isOwned ? e.call.rawValue + (e.isWriters ? StoryText.hash(e.text + e.standing.rawValue) : "") : "" }
  private static func decision(_ e: StoryElement) -> String { e.call == .none ? "" : e.call.rawValue + (e.mergedInto ?? "") }
  private static func naming(_ e: StoryElement) -> String { e.nameIsWriters ? StoryText.hash(e.name) : "" }

  /// Both sides together. Nothing the writer decided on either is dropped, unless both decided differently about the same thing:
  /// then ours stays and `lost` is true. `base` holds the decisions both sides last agreed on; without it a decision beats none.
  static func combine(mine: StoryMemory, theirs: StoryMemory, base: [String: String]? = nil) -> (memory: StoryMemory, lost: Bool) {
    var lost = false
    func takeTheirs(_ id: String, _ m: String, _ t: String) -> Bool {
      if m == t { return false }
      if let base { let b = base[id] ?? ""; if b == m { return true }; if b == t { return false } }
      if m.isEmpty { return true }
      if !t.isEmpty { lost = true }
      return false
    }
    func pick(_ m: StoryEntry, _ t: StoryEntry) -> StoryEntry { takeTheirs(m.id, decision(m), decision(t)) ? t : m }
    func union<T: Identifiable>(_ a: [T], _ b: [T], _ both: (T, T) -> T) -> [T] where T.ID == String {
      let other = Dictionary(b.map { ($0.id, $0) }) { x, _ in x }, known = Set(a.map(\.id))
      return a.map { m in other[m.id].map { both(m, $0) } ?? m } + b.filter { !known.contains($0.id) }
    }
    var out = mine
    out.version = max(mine.version, theirs.version)
    out.elements = union(mine.elements, theirs.elements) { m, t in
      var e = m
      if takeTheirs(m.id + "#name", naming(m), naming(t)) { e.name = t.name; e.nameIsWriters = t.nameIsWriters }
      if takeTheirs(m.id, decision(m), decision(t)) { e.call = t.call; if t.mergedInto != nil || m.mergedInto != nil { e.line = t.line } }
      let known = Set(([e.name] + m.aliases).map(StoryText.fold))
      e.aliases = m.aliases + ([t.name] + t.aliases).filter { !known.contains(StoryText.fold($0)) }
      e.entries = oldestFirst(union(m.entries, t.entries, pick))
      return e
    }
    out.links = union(mine.links, theirs.links) { m, t in var l = m; l.entry = pick(m.entry, t.entry); return l }
    out.events = union(mine.events, theirs.events) { m, t in var l = m; l.entry = pick(m.entry, t.entry); return l }
    out.threads = oldestFirst(union(mine.threads, theirs.threads, pick))
    out.clashes = union(mine.clashes, theirs.clashes) { m, t in
      takeTheirs(m.id, m.call == .none ? "" : m.call.rawValue, t.call == .none ? "" : t.call.rawValue) ? t : m
    }
    out.read.merge(theirs.read) { a, _ in a }

    // One side merged an element that the other went on adding to.
    for e in out.elements where e.mergedInto != nil {
      var end = e.mergedInto, steps = 0
      while let id = end, let next = out.elements.first(where: { $0.id == id })?.mergedInto, steps < 20 { end = next; steps += 1 }
      let i = out.elements.firstIndex { $0.id == e.id }!
      guard let id = end, id != e.id, steps < 20, let t = out.elements.firstIndex(where: { $0.id == id }) else {
        out.elements[i].call = .none; out.elements[i].line = ""; continue      // points nowhere: better shown than lost
      }
      let have = Set(out.elements[t].entries.map(\.id))
      out.elements[t].entries = oldestFirst(out.elements[t].entries + e.entries.filter { !have.contains($0.id) && !$0.isLine })
      out.elements[i].entries = []
    }
    out.redirect()
    // The same person noticed on both devices before they met.
    let ours = Set(mine.elements.map(\.id)), others = Set(theirs.elements.map(\.id))
    for e in out.elements where !ours.contains(e.id) && e.call != .dismissed {
      if let same = out.elements.first(where: { !others.contains($0.id) && $0.kind == e.kind && $0.call != .dismissed && !StoryText.fold(e.name).isEmpty && StoryText.fold($0.name) == StoryText.fold(e.name) }) {
        out.absorb(e.id, into: same.id)
      }
    }
    return (out, lost)
  }

  // MARK: Damaged files

  /// Reads whatever can be read. `damaged` says that something in the file could not be. nil when it is not a memory at all.
  static func read(_ data: Data) -> (memory: StoryMemory, damaged: Bool)? {
    guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    var damaged = false
    var ids = Set<String>()                                     // a link or event shares its id with its entry, so kinds are counted apart
    func decode<T: Decodable>(_ any: [String: Any]) -> T? {
      JSONSerialization.isValidJSONObject(any) ? (try? JSONSerialization.data(withJSONObject: any)).flatMap { try? JSONDecoder().decode(T.self, from: $0) } : nil
    }
    func list(_ any: Any?) -> [[String: Any]] {
      guard let any, !(any is NSNull) else { return [] }
      guard let a = any as? [Any] else { damaged = true; return [] }
      return a.compactMap { if let d = $0 as? [String: Any] { return d }; damaged = true; return nil }
    }
    func fresh<T: Identifiable>(_ x: T?) -> T? where T.ID == String {
      if let x, !x.id.isEmpty, ids.insert("\(T.self) \(x.id)").inserted { return x }
      damaged = true; return nil
    }
    func entry(_ d: [String: Any]) -> StoryEntry? {
      let base: [String: Any] = ["quote": "", "chapter": 0, "call": "none", "onPage": true, "author": "claude", "created": 0]
      guard var e: StoryEntry = fresh(decode(base.merging(d) { $1 })) else { return nil }
      if e.standing == .established, e.quote.isEmpty, !e.isWriters { e.standing = .inferred }
      return e
    }
    func nested(_ d: [String: Any]) -> [String: Any]? {
      guard let e = (d["entry"] as? [String: Any]).flatMap(entry), let raw = (try? JSONEncoder().encode(e)).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) else { damaged = true; return nil }
      return d.merging(["entry": raw]) { $1 }
    }
    var m = StoryMemory()
    m.version = o["version"] as? Int ?? 1
    m.elements = list(o["elements"]).compactMap { d in
      let base: [String: Any] = ["aliases": [String](), "line": "", "nameIsWriters": false, "call": "none"]
      guard var e: StoryElement = fresh(decode(base.merging(d) { $1 }.merging(["entries": [Any]()]) { $1 })) else { return nil }
      e.entries = list(d["entries"]).compactMap(entry)
      return e
    }
    m.links = list(o["links"]).compactMap { d in nested(d).flatMap { fresh(decode($0)) } }
    m.events = list(o["events"]).compactMap { d in nested(["when": "", "who": [String]()].merging(d) { $1 }).flatMap { fresh(decode($0)) } }
    m.threads = list(o["threads"]).compactMap(entry)
    m.clashes = list(o["clashes"]).compactMap { fresh(decode(["call": "none"].merging($0) { $1 })) }
    if let r = o["read"] { if let r = r as? [String: String] { m.read = r } else { damaged = true } }
    return (m, damaged)
  }
}
