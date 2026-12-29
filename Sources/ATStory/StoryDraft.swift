import ATCore
import Foundation

/// The draft as it stands, with an index that finds quotes fast even in a whole novel.
/// A quote matches only word for word; just the style of quote marks and the amount of white space may differ.
final class StoryDraft: Sendable {
  let text: String, chapters: [Chapter], beats: [Beat]
  private let flat: [UInt8], origin: [Int32]      // folded UTF-8, and where each byte came from (UTF-16)
  private let length: Int

  init(_ text: String, chapters: [Chapter], beats: [Beat]) {
    self.text = text; self.chapters = chapters; self.beats = beats
    (flat, origin) = Self.flatten(text); length = text.utf16.count
  }
  convenience init(_ text: String, kind: WorkKind) { let s = Beats.split(text, kind: kind); self.init(text, chapters: s.chapters, beats: s.beats) }

  #if os(Windows)
  private static func memmem(_ hay: UnsafeRawPointer, _ n: Int, _ pin: UnsafeRawPointer, _ m: Int) -> UnsafeRawPointer? {
    let first = Int32(pin.load(as: UInt8.self))
    var at = hay, left = n
    while left >= m, let p = memchr(at, first, left - m + 1) {
      if memcmp(p, pin, m) == 0 { return UnsafeRawPointer(p) }
      left -= at.distance(to: UnsafeRawPointer(p)) + 1; at = UnsafeRawPointer(p) + 1
    }
    return nil
  }
  #endif
  private static let marks: Set<UInt32> = [0x22, 0x27, 0xAB, 0xBB, 0x2018, 0x2019, 0x201A, 0x201B, 0x201C, 0x201D, 0x201E, 0x201F, 0x2039, 0x203A,
                                           0x300C, 0x300D, 0x300E, 0x300F, 0x301D, 0x301E, 0x301F, 0xFF02, 0xFF07]
  private static func flatten(_ s: String) -> ([UInt8], [Int32]) {
    var out: [UInt8] = [], at: [Int32] = [], pos: Int32 = 0
    out.reserveCapacity(s.utf8.count); at.reserveCapacity(s.utf8.count)
    func add(_ c: Unicode.Scalar, _ from: Int32) {
      if c.properties.isWhitespace { if out.last != 32 { out.append(32); at.append(from) } }
      else if marks.contains(c.value) { out.append(39); at.append(from) }
      else { for b in UTF8.encode(c)! { out.append(b); at.append(from) } }
    }
    // The same letter can be stored in two ways. Only then is the slow way needed.
    if s.unicodeScalars.elementsEqual(s.precomposedStringWithCanonicalMapping.unicodeScalars) {
      for c in s.unicodeScalars { add(c, pos); pos += Int32(UTF16.width(c)) }
    } else {
      for ch in s { for c in String(ch).precomposedStringWithCanonicalMapping.unicodeScalars { add(c, pos) }; pos += Int32(ch.utf16.count) }
    }
    return (out, at)
  }
  private static func needle(_ q: String) -> [UInt8] {
    var n = flatten(q).0[...]
    while let c = n.first, c == 32 || c == 39 { n.removeFirst() }
    while let c = n.last, c == 32 || c == 39 { n.removeLast() }
    return Array(n)
  }

  /// Where `quote` is, and its words exactly as the writer typed them. Of several places, the one in or nearest to `near`.
  func find(_ quote: String, near: NSRange? = nil) -> (range: NSRange, words: String)? {
    let n = Self.needle(quote)
    guard n.count > 1, flat.count >= n.count else { return nil }
    var hits: [NSRange] = []
    flat.withUnsafeBytes { hay in
      n.withUnsafeBytes { pin in
        var from = 0
        while from + n.count <= hay.count, hits.count < 200, let p = memmem(hay.baseAddress! + from, hay.count - from, pin.baseAddress!, n.count) {
          let i = hay.baseAddress!.distance(to: UnsafeRawPointer(p)), j = i + n.count
          from = i + 1
          let lo = Int(origin[i]), hi = j < origin.count ? Int(origin[j]) : length
          if wholeWords(lo, hi) { hits.append(NSRange(location: lo, length: hi - lo)); if near == nil { return } }
        }
      }
    }
    guard var best = hits.first else { return nil }
    if let near {
      func far(_ r: NSRange) -> Int { NSIntersectionRange(r, near).length > 0 ? 0 : min(abs(r.location - near.location), abs(r.location - NSMaxRange(near))) }
      best = hits.min { far($0) < far($1) }!
    }
    // White space that followed the match in the draft is not part of it.
    var words = (text as NSString).substring(with: best)
    while let c = words.last, c.isWhitespace { words.removeLast() }
    best.length = words.utf16.count
    return (best, words)
  }
  private func wholeWords(_ lo: Int, _ hi: Int) -> Bool {
    let s = text as NSString
    func joins(_ i: Int, _ j: Int) -> Bool {
      guard i >= 0, j < length else { return false }
      func letter(_ k: Int) -> Bool { let c = s.character(at: k); return UnicodeScalar(c).map { CharacterSet.alphanumerics.contains($0) && !StoryText.unspaced($0.value) } ?? false }
      return letter(i) && letter(j)
    }
    return !joins(lo - 1, lo) && !joins(hi - 1, hi)
  }
  /// Words the page really has, long enough to carry a statement.
  func evidence(_ quote: String, near: NSRange? = nil) -> (range: NSRange, words: String)? {
    guard let hit = find(quote, near: near) else { return nil }
    let letters = StoryText.words(hit.words)
    let dense = letters.joined().unicodeScalars.contains { StoryText.unspaced($0.value) }
    return letters.count >= 2 || letters.joined().count >= (dense ? 3 : 8) ? hit : nil
  }
  func chapter(at location: Int) -> Int { chapters.last { $0.range.location <= location }?.id ?? 0 }

  // MARK: What has been read

  /// Read marks belong to paragraphs, not beats: beats shift whenever something is written above them.
  struct Passage: Equatable { var chapter: Int, range: NSRange, text: String, marks: [String] }
  static func mark(_ paragraph: String) -> String? { let f = StoryText.fold(paragraph); return f.isEmpty ? nil : StoryText.hash(f) }
  static func marks(_ text: String) -> [String] { text.components(separatedBy: .newlines).compactMap(mark) }

  /// The parts of each beat not read yet, from the first new paragraph to the last.
  func unread(_ read: [String: String]) -> [Passage] {
    beats.compactMap { b in
      let s = b.text as NSString
      var first: Int?, end = 0, new: [String] = []
      s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: .byParagraphs) { line, r, _, _ in
        guard let line, let m = Self.mark(line), read[m] == nil else { return }
        first = first ?? r.location; end = NSMaxRange(r); new.append(m)
      }
      guard let first else { return nil }
      let r = NSRange(location: first, length: end - first)
      return Passage(chapter: b.chapter, range: NSRange(location: b.range.location + first, length: r.length), text: s.substring(with: r), marks: new)
    }
  }
  /// The last words before a place, from a paragraph's start where possible.
  func before(_ location: Int, limit: Int = 1200) -> String {
    let s = text as NSString, from = max(0, location - limit)
    let part = s.substring(with: s.rangeOfComposedCharacterSequences(for: NSRange(location: from, length: location - from)))
    if from > 0, let cut = part.firstIndex(of: "\n"), part.distance(from: cut, to: part.endIndex) > limit / 3 { return String(part[cut...]).trimmingCharacters(in: .whitespacesAndNewlines) }
    return part.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
