import Foundation

public enum LastLine {
  /// The last thing written: the final sentence or two of the final line, without Markdown marks, and where it ends.
  public static func of(_ text: String) -> (line: String, end: Int) {
    let ns = text as NSString
    var end = ns.length
    while end > 0, let u = UnicodeScalar(ns.character(at: end - 1)), CharacterSet.whitespacesAndNewlines.contains(u) { end -= 1 }
    guard end > 0 else { return ("", 0) }
    let para = ns.paragraphRange(for: NSRange(location: end - 1, length: 0))
    let line = ns.substring(with: NSRange(location: para.location, length: end - para.location)).trimmingCharacters(in: .whitespacesAndNewlines)
    var parts: [String] = []
    line.eachPiece(.sentences) { s, _, _ in parts.append(s) }
    var out = ""
    for p in parts.reversed() { if out.isEmpty || out.count + p.count <= 90 { out = p + out } else { break } }
    out = out.trimmingCharacters(in: CharacterSet(charactersIn: "#> ").union(.whitespacesAndNewlines)).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "*", with: "")
    if out.count > 170 { let tail = out.suffix(150); out = "…" + (tail.firstIndex(of: " ").map { String(tail[tail.index(after: $0)...]) } ?? String(tail)) }
    return (out.isEmpty ? line : out, end)
  }
}

public enum NextLine {
  /// Notes that begin like this are a line the writer left for next time.
  public static let mark = "And then: "
  public static func of(_ notes: [Note]) -> String? { notes.last { $0.author == "you" && $0.status == .open && $0.text.hasPrefix(mark) }.map { String($0.text.dropFirst(mark.count)) } }
}

/// Short pieces of the writer's own words.
public enum Excerpt {
  /// A passage short enough to underline: the last sentence of a long one.
  public static func anchor(_ t: String) -> String {
    guard t.count > 220 else { return t }
    var last = t
    t.eachPiece(.sentences) { s, _, _ in if s.count > 12 { last = s.trimmingCharacters(in: .whitespacesAndNewlines) } }
    return last.count > 260 ? String(last.prefix(200)) : last
  }

  /// The first few words of a beat, cut where a thought ends if one ends soon enough.
  public static func caption(_ t: String) -> String {
    let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
    var first = s
    s.eachPiece(.sentences) { x, _, stop in first = x.trimmingCharacters(in: .whitespacesAndNewlines); stop = true }
    first = first.split(separator: "\n").first.map(String.init) ?? first
    if first.count <= 90, first.split(separator: " ").count <= 14 { return first }
    var n = 0, end = first.startIndex
    first.eachPiece(.words) { _, r, stop in n += 1; if n > 12 { stop = true } else { end = r.upperBound } }
    return String(first[..<end])
  }
}
