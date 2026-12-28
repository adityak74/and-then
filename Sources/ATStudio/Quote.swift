import Foundation

/// The caption is the writer's own words, in any language, or it is nothing.
enum Quote {
  static let maxWords = 18, maxCharacters = 140, maxUnspaced = 42     // unspaced: Chinese, Japanese, Thai and other scripts without spaces

  /// The part of `beat` that `quote` stands for, exactly as the writer typed it. Falls back to the start of the first sentence.
  static func verified(_ quote: String?, in beat: String) -> String {
    let asked = (quote ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    for q in [asked, strip(asked)] where !q.isEmpty { if let hit = find(q, in: beat) { return shorten(hit) } }
    let lines = beat.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    let line = lines.first { !heading($0) } ?? lines.first ?? ""
    var sentence = line
    line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { s, _, _, stop in
      if let s, s.contains(where: \.isLetter) { sentence = s; stop = true }
    }
    // The system does not end sentences at every script's marks (Ethiopic, Myanmar, Khmer), so look for those too.
    if let i = sentence.firstIndex(where: { "。！？｡।॥؟۔።၊။។".contains($0) }), i > sentence.startIndex {
      var end = sentence.index(after: i)
      while end < sentence.endIndex, "」』”’\"）)".contains(sentence[end]) { end = sentence.index(after: end) }
      sentence = String(sentence[..<end])
    }
    return shorten(sentence.trimmingCharacters(in: .whitespaces))
  }

  private static func heading(_ l: String) -> Bool {
    let shouted = l == l.uppercased() && l != l.lowercased()          // only scripts with capitals can shout
    return l.hasPrefix("#") || l.hasPrefix(".") || shouted || !l.contains(where: { $0.isLetter || $0.isNumber }) || (l.hasPrefix("(") && l.hasSuffix(")"))
  }
  static func unspaced(_ c: Character) -> Bool {
    guard let v = c.unicodeScalars.first?.value else { return false }
    return (0x0E00...0x0EFF).contains(v) || (0x1000...0x109F).contains(v) || (0x1780...0x17FF).contains(v) || (0x2E80...0x2FDF).contains(v)
      || (0x3040...0x30FF).contains(v) || (0x3400...0x9FFF).contains(v) || (0xF900...0xFAFF).contains(v) || (0x20000...0x323AF).contains(v)
  }
  private static func strip(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”«»„…「」『』"))) }

  /// Cuts at a word boundary, never adding anything of its own.
  static func shorten(_ s: String) -> String {
    let long = s.filter(unspaced).count * 2 > s.count, limit = long ? maxUnspaced : maxCharacters
    var words = 0, end = s.startIndex, used = 0, cut = false
    s.enumerateSubstrings(in: s.startIndex..., options: .byWords) { _, r, _, stop in
      words += 1
      used += s.distance(from: end, to: r.upperBound)
      if used > limit || (!long && words > maxWords) { cut = true; stop = true; return }
      end = r.upperBound
    }
    if !cut { return s.count <= limit + 20 ? s : String(s.prefix(limit)) }
    if end == s.startIndex { return String(s.prefix(limit)) }
    while end < s.endIndex, ".!?”\"。！？」』।؟۔".contains(s[end]) { end = s.index(after: end) }
    return String(s[..<end])
  }

  /// Matches across curly and straight quotes, dash shapes, runs of space and markdown emphasis, but returns the original characters.
  private static func find(_ q: String, in text: String) -> String? {
    func plain(_ c: Character) -> Character? {
      switch c {
      case "“", "”", "„": return "\""
      case "‘", "’": return "'"
      case "—", "–": return "-"
      case "*", "_": return nil
      default: let l = c.lowercased(); return c.isWhitespace ? " " : l.count == 1 ? Character(l) : c
      }
    }
    func flat(_ s: String) -> (chars: [Character], at: [String.Index]) {
      var out: [Character] = [], at: [String.Index] = []
      for i in s.indices { guard let c = plain(s[i]), !(c == " " && (out.last ?? " ") == " ") else { continue }; out.append(c); at.append(i) }
      return (out, at)
    }
    let needle = flat(q).chars, hay = flat(text)
    guard needle.count > 1, hay.chars.count >= needle.count else { return nil }
    func word(_ c: Character) -> Bool { (c.isLetter || c.isNumber) && !unspaced(c) }
    for i in 0...(hay.chars.count - needle.count) where hay.chars[i] == needle[0] {
      let j = i + needle.count
      guard hay.chars[i..<j].elementsEqual(needle) else { continue }
      if i > 0, word(needle[0]), word(hay.chars[i - 1]) { continue }
      if j < hay.chars.count, word(needle.last!), word(hay.chars[j]) { continue }
      // A line of speech keeps both its marks: «Be quiet," she said» takes back the one it lost.
      var lo = i, hi = j - 1
      if hay.chars[i..<j].filter({ $0 == "\"" }).count % 2 == 1 {
        if i > 0, hay.chars[i - 1] == "\"" { lo -= 1 } else if j < hay.chars.count, hay.chars[j] == "\"" { hi += 1 }
      }
      return String(text[hay.at[lo]...hay.at[hi]])
    }
    return nil
  }
}
