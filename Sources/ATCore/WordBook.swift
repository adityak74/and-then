import Foundation
#if os(Windows)
import CWin
#else
import SQLite3
import CoreServices
#endif

public struct WordSense: Equatable, Sendable {
  public var word: String            // the word this meaning belongs to: "make" when "making" was looked up
  public var part: String            // "noun", "verb", "adjective", "adverb"
  public var meaning: String
  public var examples: [String], synonyms: [String], opposites: [String], broader: [String]
}
public struct WordEntry: Equatable, Sendable {
  public var word: String            // the dictionary form
  public var asked: String           // what was looked up ("knew" for "know")
  public var sound: String?          // IPA
  public var senses: [WordSense]
}

/// The offline English dictionary and thesaurus that ships with the app. Nothing looked up leaves the Mac.
public final class WordBook: @unchecked Sendable {
  public static let shared = WordBook()
  private let lock = NSLock()
  private var db: OpaquePointer?

  public init(file: URL? = WordBook.bundled) {
    guard let file, sqlite3_open_v2("file:\(Self.slashed(file).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!)?immutable=1", &db,
                                    SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else { sqlite3_close(db); db = nil; return }
  }
  deinit { sqlite3_close(db) }
  public var isAvailable: Bool { db != nil }

  /// SQLite wants "file:/C:/…" on Windows.
  private static func slashed(_ u: URL) -> String { u.path.hasPrefix("/") ? u.path : "/" + u.path }

  /// Inside the app, or in the source folder when running a bare build.
  public static var bundled: URL? {
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return [Bundle.main.resourceURL, source.appendingPathComponent("Resources")].compactMap { $0?.appendingPathComponent("Words/words.sqlite") }
      .first { FileManager.default.fileExists(atPath: $0.path) }
  }

  /// Finds a word, its irregular forms ("knew") or its regular ones ("kettles", "stopped"). nil when it is not in the book.
  public func look(_ asked: String) -> WordEntry? {
    let w = asked.trimmingCharacters(in: CharacterSet.alphanumerics.inverted).replacingOccurrences(of: "\u{2019}", with: "'")
    guard !w.isEmpty, w.utf8.count < 100 else { return nil }
    lock.lock(); defer { lock.unlock() }
    // The word itself, then what it is a form of: "saw" is a tool and also "see"; "making" is a noun and also "make".
    let own = read(w), irregular = rows("select word from form where form = ?", w).map { $0[0] }
    var bases = irregular + Self.bases(w)
    if w.lowercased().hasSuffix("'s") { bases.insert(String(w.dropLast(2)), at: 0) }
    var senses = own, seen = Set([w.lowercased()]), foundRegular = false
    for t in bases where seen.insert(t.lowercased()).inserted {
      let isIrregular = irregular.contains(t)
      if !isIrregular, foundRegular || (!own.isEmpty && !["ed", "ing"].contains(where: w.lowercased().hasSuffix)) { continue }
      let more = read(t).filter { own.isEmpty || $0.part == "verb" || (isIrregular && $0.part != "noun") }
      if !more.isEmpty, !isIrregular { foundRegular = true }
      senses += more
    }
    guard !senses.isEmpty else { return nil }
    let word = senses[0].word
    return WordEntry(word: word, asked: w, sound: rows("select ipa from sound where word = ? limit 1", word).first?[0], senses: senses)
  }

  /// Words that begin with these letters, for a search field.
  public func words(startingWith s: String, limit: Int = 12) -> [String] {
    guard !s.isEmpty else { return [] }
    lock.lock(); defer { lock.unlock() }
    return rows("select distinct shown from sense where word >= ?1 and word < ?1 || char(1114111) order by length(word), word limit \(max(1, min(limit, 100)))", s).map { $0[0] }
  }

  /// The definition from the Mac's own dictionaries: other languages, as chosen in the Dictionary app.
  public static func system(_ word: String) -> String? {
    #if os(Windows)
    return nil                                                                // Windows has no dictionary of its own to ask
    #else
    let n = word as NSString
    return DCSCopyTextDefinition(nil, n, CFRange(location: 0, length: n.length))?.takeRetainedValue() as String?
    #endif
  }

  static func bases(_ word: String) -> [String] {
    let w = word.lowercased()
    var out: [String] = []
    func swap(_ end: String, _ with: String...) { if w.hasSuffix(end), w.count > end.count + 1 { out += with.map { w.dropLast(end.count) + $0 } } }
    swap("ies", "y"); swap("ves", "f", "fe"); swap("es", "e", ""); swap("s", "")
    swap("ied", "y"); swap("ed", "e", ""); swap("ing", "e", ""); swap("ier", "y"); swap("iest", "y"); swap("er", "e", ""); swap("est", "e", "")
    for end in ["ed", "ing", "er", "est"] where w.hasSuffix(end) {           // stopped -> stop
      let stem = w.dropLast(end.count)
      if stem.count > 2, let l = stem.last, l == stem.dropLast().last { out.append(String(stem.dropLast())) }
    }
    return out
  }

  private func read(_ w: String) -> [WordSense] {
    let parts = ["n": "noun", "v": "verb", "a": "adjective", "s": "adjective", "r": "adverb"]
    let list = { (s: String) in s.split(separator: "\n").map(String.init) }
    return rows("""
      select s.shown, s.pos, y.def, y.ex, y.members, s.ant, coalesce(b.members, ''), y.near from sense s join syn y on y.id = s.syn left join syn b on b.id = y.broader
      where s.word = ?1 order by s.shown != ?1, case s.pos when 'n' then 0 when 'v' then 1 when 'r' then 3 else 2 end, s.rank
      """, w).map { r in
      var same = list(r[4]).filter { $0.caseInsensitiveCompare(r[0]) != .orderedSame }
      if same.count < 4 {                                                     // adjectives keep their near synonyms next door
        for id in r[7].split(separator: " ").prefix(8) { same += rows("select members from syn where id = ?", String(id)).flatMap { list($0[0]) } }
      }
      var seen = Set([r[0].lowercased()])
      return WordSense(word: r[0], part: parts[r[1]] ?? "word", meaning: r[2], examples: list(r[3]), synonyms: Array(same.filter { seen.insert($0.lowercased()).inserted }.prefix(12)),
                              opposites: list(r[5]), broader: list(r[6]))
    }
  }

  private func rows(_ sql: String, _ args: String...) -> [[String]] {
    var s: OpaquePointer?
    guard db != nil, sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(s) }
    for (i, a) in args.enumerated() { sqlite3_bind_text(s, Int32(i + 1), a, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
    var out: [[String]] = []
    while sqlite3_step(s) == SQLITE_ROW { out.append((0..<sqlite3_column_count(s)).map { c in sqlite3_column_text(s, c).map { String(cString: $0) } ?? "" }) }
    return out
  }
}
