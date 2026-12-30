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
