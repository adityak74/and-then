import ATCore
import Foundation

/// One unfinished (or finished) piece as the drawer shows it.
struct Piece: Identifiable, Equatable {
  var project: Project
  var next: String?         // the line left for next time
  var lastLine: String
  var caret: Int            // just after that line
  var words: Int
  var panels: [Panel]       // the latest few
  var panelCount: Int
  var reels: [(index: Int, title: String)]   // chapters that have panels
  var id: String { project.id }
  /// Its row in the drawer. A row that only moved to the other list would keep its old words and menu, so there it is a new one.
  var place: String { (project.finished ? "finished/" : "open/") + id }
  static func == (a: Piece, b: Piece) -> Bool { a.project == b.project && a.next == b.next && a.lastLine == b.lastLine && a.words == b.words && a.panels == b.panels && a.panelCount == b.panelCount }
}

enum LastLine {
  /// The last thing written: the final sentence or two of the final line, without Markdown marks, and where it ends.
  static func of(_ text: String) -> (line: String, end: Int) {
    let ns = text as NSString
    var end = ns.length
    while end > 0, let u = UnicodeScalar(ns.character(at: end - 1)), CharacterSet.whitespacesAndNewlines.contains(u) { end -= 1 }
    guard end > 0 else { return ("", 0) }
    let para = ns.paragraphRange(for: NSRange(location: end - 1, length: 0))
    let line = ns.substring(with: NSRange(location: para.location, length: end - para.location)).trimmingCharacters(in: .whitespacesAndNewlines)
    var parts: [String] = []
    line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { s, _, _, _ in if let s { parts.append(s) } }
    var out = ""
    for p in parts.reversed() { if out.isEmpty || out.count + p.count <= 90 { out = p + out } else { break } }
    out = out.trimmingCharacters(in: CharacterSet(charactersIn: "#> ").union(.whitespacesAndNewlines)).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "*", with: "")
    if out.count > 170 { let tail = out.suffix(150); out = "…" + (tail.firstIndex(of: " ").map { String(tail[tail.index(after: $0)...]) } ?? String(tail)) }
    return (out.isEmpty ? line : out, end)
  }
}

enum Say {
  /// "Begun June 3, finished December 29", with years only when they differ.
  static func span(_ begun: Date, _ ended: Date?, calendar c: Calendar = .current, locale: Locale = .current) -> String {
    let years = c.component(.year, from: begun) != c.component(.year, from: ended ?? Date())
    var f = Date.FormatStyle(locale: locale, calendar: c, timeZone: c.timeZone).day().month(.wide)
    if years { f = f.year() }
    guard let ended else { return "Begun \(begun.formatted(f))" }
    return c.isDate(begun, inSameDayAs: ended) ? "Begun and finished \(ended.formatted(f))" : "Begun \(begun.formatted(f)), finished \(ended.formatted(f))"
  }
  static func words(_ n: Int) -> String { n == 1 ? "1 word" : "\(n.formatted()) words" }
  static func left(_ d: Date, now: Date = Date()) -> String {
    let c = Calendar.current
    if c.isDate(d, inSameDayAs: now) { return "left today" }
    if let y = c.date(byAdding: .day, value: -1, to: now), c.isDate(d, inSameDayAs: y) { return "left yesterday" }
    if now.timeIntervalSince(d) < 6 * 86400 { return "left on \(d.formatted(.dateTime.weekday(.wide)))" }
    if c.component(.year, from: d) == c.component(.year, from: now) { return "left in \(d.formatted(.dateTime.month(.wide)))" }
    return "left in \(d.formatted(.dateTime.month(.wide).year()))"
  }
}
extension WorkKind {
  var untitled: String { "Untitled \(label)" }
}
