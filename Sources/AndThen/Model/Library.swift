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
