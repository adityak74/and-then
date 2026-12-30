import Foundation

/// Splits a draft into chapters and drawable beats, and keeps panels attached to the beats they were drawn from.
/// Works in every script: text with spaces is scanned as bytes; Chinese, Japanese, Thai and the like go through the system's word breaker.
public enum Beats {
  private static let target = 120

  // MARK: Splitting

  private enum LineKind { case blank, text, chapter, heading, sceneBreak, sceneHeading }
  private struct Line {
    var kind: LineKind
    var bytes: Range<Int>          // UTF-8, without the line ending
    var start: Int, end: Int       // UTF-16, without the line ending
    var words: Int
    var endsUnit: Bool             // a beat may end after this line
  }

  /// Ranges are UTF-16.
  public static func split(_ text: String, kind: WorkKind) -> (chapters: [Chapter], beats: [Beat]) {
    var text = text
    return text.withUTF8 { split(bytes: $0, kind: kind) }
  }

  private static func split(bytes b: UnsafeBufferPointer<UInt8>, kind: WorkKind) -> (chapters: [Chapter], beats: [Beat]) {
    func string(_ r: Range<Int>) -> String { String(decoding: UnsafeBufferPointer(rebasing: b[r]), as: UTF8.self) }
    var lines: [Line] = [], unspaced: [Int] = []
    var u16 = 0, afterBlank = true
    forEachLine(b) { r, ending in
      let scan = scan(b, r), start = u16
      u16 += scan.utf16 + ending
      let kind = scan.blank ? .blank : classify(b, r, string, screenplay: kind == .screenplay, afterBlank: afterBlank)
      if scan.unspaced { unspaced.append(lines.count) }
      lines.append(Line(kind: kind, bytes: r, start: start, end: start + scan.utf16, words: scan.words, endsUnit: true))
      afterBlank = kind != .text
    }
    for (i, n) in zip(unspaced, WordBreaker.shared.counts(unspaced.map { string(lines[$0].bytes) })) { lines[i].words = n }
    if kind != .screenplay { ignoreMarksInCode(&lines, b) }
    // Hard-wrapped lines run on until one ends a sentence. Nobody hard-wraps at 40 words, or in scripts without spaces.
    let noWrap = Set(unspaced)
    for i in lines.indices where lines[i].kind == .text {
      lines[i].endsUnit = kind != .screenplay && (lines[i].words >= 40 || noWrap.contains(i) || endsSentence(b, lines[i].bytes))
    }

    // Chapters
    var chapters: [Chapter] = [], chapterLines: [Int] = []
    func open(_ title: String, at start: Int, line: Int) {
      if let last = chapters.indices.last { chapters[last].range.length = start - chapters[last].range.location }
      chapters.append(Chapter(id: chapters.count, title: title, range: NSRange(location: start, length: 0)))
      chapterLines.append(line)
    }
    for (i, l) in lines.enumerated() {
      if l.kind == .chapter {
        let title = string(l.bytes).trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespaces))
        open(title, at: chapters.isEmpty ? 0 : l.start, line: i)
      } else if l.kind != .blank, chapters.isEmpty { open("", at: 0, line: i) }
    }
    if chapters.isEmpty { open("", at: 0, line: 0) }
    chapters[chapters.count - 1].range.length = u16 - chapters[chapters.count - 1].range.location

    // Beats
    var beats: [Beat] = [], chapter = 0
    var first: Int?, last = 0, words = 0, hasText = false      // the beat being gathered, as line indices
    func close() {
      if let f = first, hasText {
        let range = NSRange(location: lines[f].start, length: lines[last].end - lines[f].start)
        beats.append(Beat(id: beats.count, chapter: chapter, range: range, text: string(lines[f].bytes.lowerBound..<lines[last].bytes.upperBound)))
      }
      first = nil; words = 0; hasText = false
    }
    var i = 0
    while i < lines.count {
      while chapter + 1 < chapterLines.count, chapterLines[chapter + 1] <= i { close(); chapter += 1 }
      switch lines[i].kind {
      case .blank: i += 1
      case .chapter, .heading, .sceneBreak: close(); i += 1
      case .sceneHeading: close(); first = i; last = i; words = lines[i].words; i += 1
      case .text:
        var j = i, unit = lines[i].words
        while !lines[j].endsUnit, j + 1 < lines.count, lines[j + 1].kind == .text { j += 1; unit += lines[j].words }
        if hasText, words >= target / 2, words + unit > target * 3 / 2 { close() }
        if first == nil { first = i }
        last = j; words += unit; hasText = true
        if words >= target { close() }
        i = j + 1
      }
    }
    close()
    return (chapters, beats)
  }

  /// Calls back with each line's bytes and the length of its ending (LF or CRLF).
  private static func forEachLine(_ b: UnsafeBufferPointer<UInt8>, _ body: (Range<Int>, Int) -> Void) {
    guard let base = b.baseAddress else { return }
    var pos = 0
    while pos < b.count {
      let newline = memchr(base + pos, 10, b.count - pos).map { base.distance(to: $0.assumingMemoryBound(to: UInt8.self)) }
      let stop = newline ?? b.count
      let end = newline != nil && stop > pos && b[stop - 1] == 13 ? stop - 1 : stop
      body(pos..<end, stop - end + (newline == nil ? 0 : 1))
      pos = stop + (newline == nil ? 0 : 1)
    }
  }

  private static let ornaments: Set<Character> = ["◇", "◆", "※", "⁂", "✽", "❖", "☆", "★", "■", "□", "○", "●", "۞", "۩", "❦", "❧"]
  private static let rules: Set<Character> = ["*", "-", "_", "=", "＊", "－", "＿", "—", "–", "―", "─", "━", "～", "~", "⁎", "•"]

  private static func classify(_ b: UnsafeBufferPointer<UInt8>, _ r: Range<Int>, _ string: (Range<Int>) -> String, screenplay: Bool, afterBlank: Bool) -> LineKind {
    var lo = r.lowerBound
    while b[lo] == 32 || b[lo] == 9, lo + 1 < r.upperBound { lo += 1 }
    let c = b[lo], rest = lo..<r.upperBound
    if c == 35 {                                               // #
      var level = 0
      while lo + level < rest.upperBound, b[lo + level] == 35 { level += 1 }
      if level <= 6, lo + level < rest.upperBound, screenplay || b[lo + level] == 32 || b[lo + level] == 9 { return level <= 2 ? .chapter : .heading }
    }
    if rest.count <= 60, c >= 0x80 || [42, 45, 95, 126].contains(c) || (screenplay && c == 61) {
      let marks = string(rest).filter { !$0.isWhitespace && $0 != "\u{200E}" && $0 != "\u{200F}" }
      if !marks.isEmpty, marks.allSatisfy(ornaments.contains) { return .sceneBreak }
      if marks.count >= 3, rules.contains(marks.first!), Set(marks).count == 1 { return .sceneBreak }
    }
    return screenplay && afterBlank && isSceneHeading(string(rest)) ? .sceneHeading : .text
  }

  /// INT./EXT. and friends, a forced ".HEADING", or the "○" that opens a scene in Japanese scripts.
  private static func isSceneHeading(_ s: String) -> Bool {
    if let c = s.first, c == "." || c == "○" || c == "〇" {
      return s.dropFirst().first { c == "." || !$0.isWhitespace }.map { $0.isLetter || $0.isNumber } ?? false
    }
    let head = s.prefix(9).uppercased()
    return ["INT./EXT", "INT/EXT", "EXT./INT", "EXT/INT", "I/E", "INT", "EXT", "EST"].contains { p in
      guard head.hasPrefix(p) else { return false }
      let next = head.dropFirst(p.count).first
      return next == "." || next == " "
    }
  }

  private static let sentenceEnds: Set<Unicode.Scalar> = [
    ".", "!", "?", ":", "\"", "'", ")", "]", "*", "_", "”", "’", "»", "…", "‽",
    "؟", "۔", "।", "॥", "։", "።", "።", "။", "។", "༎", "꯫",       // Arabic, Urdu, Indic, Armenian, Ethiopic, Burmese, Khmer, Tibetan, Meitei
    "。", "！", "？", "」", "』", "：", "）", "｡",
  ]
  private static func endsSentence(_ b: UnsafeBufferPointer<UInt8>, _ r: Range<Int>) -> Bool {
    let tail = String(decoding: b[max(r.lowerBound, r.upperBound - 24)..<r.upperBound], as: UTF8.self).unicodeScalars
    return tail.last { !$0.properties.isWhitespace && !$0.properties.isDefaultIgnorableCodePoint && $0.value != 0x200F && $0.value != 0x200E }.map(sentenceEnds.contains) ?? false
  }

  /// `# comment` or `---` inside a closed ``` fence is code, not structure.
  private static func ignoreMarksInCode(_ lines: inout [Line], _ b: UnsafeBufferPointer<UInt8>) {
    var open: Int?
    for i in lines.indices where lines[i].kind == .text {
      let s = lines[i].bytes.lowerBound
      guard lines[i].bytes.count >= 3, b[s] == 96, b[s + 1] == 96, b[s + 2] == 96 else { continue }
      if let o = open {
        for k in o...i where lines[k].kind != .blank { lines[k].kind = .text }
        open = nil
      } else { open = i }
    }
  }

  // MARK: Counting

  /// Words, in any script and the same on every Mac whatever its language. Emoji and loose punctuation are not words.
  public static func words(_ text: String) -> Int {
    var text = text, total = 0, unspaced: [String] = []
    text.withUTF8 { b in
      forEachLine(b) { r, _ in
        let s = scan(b, r)
        if s.unspaced { unspaced.append(String(decoding: UnsafeBufferPointer(rebasing: b[r]), as: UTF8.self)) } else { total += s.words }
      }
    }
    return WordBreaker.shared.counts(unspaced).reduce(total, +)
  }

  /// One pass over a line's bytes. `unspaced` means it holds a script written without spaces, so `words` must come from WordBreaker.
  private static func scan(_ b: UnsafeBufferPointer<UInt8>, _ r: Range<Int>) -> (words: Int, utf16: Int, blank: Bool, unspaced: Bool) {
    guard !r.isEmpty else { return (0, 0, true, false) }
    let p = b.baseAddress!, end = r.upperBound
    var words = 0, utf16 = 0, inWord = false, blank = true, unspaced = false, i = r.lowerBound
    while i < end {
      let c = p[i]
      if c < 0x80 {
        utf16 += 1; i += 1
        if c == 32 || (c >= 9 && c <= 13) { inWord = false; continue }
        blank = false
        if !inWord, (c | 32) >= 97 && (c | 32) <= 122 || c >= 48 && c <= 57 { inWord = true; words += 1 }
        continue
      }
      let size = c >= 0xF0 ? 4 : c >= 0xE0 ? 3 : 2, d = p[i + 1], e = size > 2 ? p[i + 2] : 0
      utf16 += size == 4 ? 2 : 1; i += size
      if (c == 0xC2 && d == 0xA0) || (c == 0xE3 && d == 0x80 && e == 0x80) { inWord = false; continue }   // no-break and ideographic space
      blank = false
      var letter = true
      switch c {
      case 0xC2: letter = false                                                      // Latin-1 punctuation
      case 0xD6: letter = d != 0x89                                                  // Armenian full stop
      case 0xD8: letter = d != 0x8C && d != 0x9B && d != 0x9F                         // Arabic comma, semicolon, question mark
      case 0xDB: letter = d != 0x94                                                  // Urdu full stop
      case 0xE0:
        if d == 0xA5, e == 0xA4 || e == 0xA5 { letter = false }                       // dandas
        if d >= 0xB8 { unspaced = true }                                             // Thai, Lao, Tibetan
      case 0xE1: if d <= 0x82 || d == 0x9E || d == 0x9F { unspaced = true }           // Burmese, Khmer
      case 0xE2: letter = d >= 0xB0                                                  // dashes, curly quotes, symbols
      case 0xE3...0xE9: unspaced = true                                              // kana, Han and their punctuation
      case 0xEF: if d == 0xB8 { letter = false } else if d >= 0xBC && d <= 0xBE { unspaced = true }   // variation selectors; full- and half-width
      case 0xF0: if d == 0x9F { letter = false } else if d >= 0xA0 { unspaced = true }                // emoji; rare Han
      default: break
      }
      if letter, !inWord { inWord = true; words += 1 }
    }
    return (words, utf16, blank, unspaced)
  }

  /// Dictionary word breaking is slow for Thai (about a second for a book), so counts are remembered per line and
  /// new lines are counted on all cores. After the first pass only edited lines cost anything.
  private final class WordBreaker: @unchecked Sendable {
    static let shared = WordBreaker()
    private let lock = NSLock()
    private var known: [String: Int] = [:]

    func counts(_ lines: [String]) -> [Int] {
      guard !lines.isEmpty else { return [] }
      var result = lock.withLock { lines.map { known[$0] ?? -1 } }
      let missing = result.indices.filter { result[$0] < 0 }
      guard !missing.isEmpty else { return result }
      let chunk = 16, chunks = (missing.count + chunk - 1) / chunk
      result.withUnsafeMutableBufferPointer { out in
        let out = UnsafeMutableBufferPointer(rebasing: out[...])
        DispatchQueue.concurrentPerform(iterations: chunks) { c in
          for k in missing[(c * chunk)..<min(missing.count, (c + 1) * chunk)] { out[k] = Self.count(lines[k]) }
        }
      }
      lock.withLock {
        if known.count > 40_000 { known.removeAll() }
        for k in missing { known[lines[k]] = result[k] }
      }
      return result
    }
    private static func count(_ s: String) -> Int {
      #if os(Windows)
      return Win.pieces(s as NSString, .words).count
      #else
      let s = s as NSString
      var n = 0
      s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: [.byWords, .substringNotRequired]) { _, _, _, _ in n += 1 }
      return n
      #endif
    }
  }

  // MARK: Matching

  /// Beat id -> its panel. Identical text first, then the best word overlap above 0.35. Each panel is used once; ties go to the newest.
  public static func match(beats: [Beat], panels: [Panel]) -> [Int: Panel] {
    guard !beats.isEmpty, !panels.isEmpty else { return [:] }
    let newest = panels.enumerated().sorted { ($0.element.created, $0.offset) > ($1.element.created, $1.offset) }.map(\.element)
    var byText: [String: [Int]] = [:]
    for (i, p) in newest.enumerated().reversed() { byText[p.beatText, default: []].append(i) }   // newest last
    var result: [Int: Panel] = [:], used = Set<Int>()
    for beat in beats {
      if let i = byText[beat.text]?.popLast() { result[beat.id] = newest[i]; used.insert(i) }
    }
    let openBeats = beats.filter { result[$0.id] == nil }
    guard !openBeats.isEmpty, used.count < newest.count else { return result }
    let sets = openBeats.map { tokens($0.text) }
    var index: [String: [Int]] = [:]
    for (i, s) in sets.enumerated() { for w in s { index[w, default: []].append(i) } }
    var pairs: [(score: Double, panel: Int, beat: Int)] = []
    for (pi, panel) in newest.enumerated() where !used.contains(pi) {
      let mine = tokens(panel.beatText)
      var shared = [Int](repeating: 0, count: sets.count)
      for w in mine { for i in index[w] ?? [] { shared[i] += 1 } }
      for (i, n) in shared.enumerated() where n > 0 {
        let score = Double(n) / Double(mine.count + sets[i].count - n)
        if score > 0.35 { pairs.append((score, pi, i)) }
      }
    }
    pairs.sort { ($1.score, $0.panel, $0.beat) < ($0.score, $1.panel, $1.beat) }
    for p in pairs where !used.contains(p.panel) && result[openBeats[p.beat].id] == nil {
      result[openBeats[p.beat].id] = newest[p.panel]; used.insert(p.panel)
    }
    return result
  }

  /// True when so much of what was drawn is gone that the panel no longer shows it. Writing on does not count.
  public static func isStale(_ panel: Panel, for beat: Beat) -> Bool {
    if panel.beatText == beat.text { return false }
    let a = tokens(panel.beatText), b = tokens(beat.text), n = a.intersection(b).count
    return a.isEmpty ? !b.isEmpty : Double(n) / Double(a.count) < 0.6
  }

  /// What overlap is measured in: words, or short overlapping runs of characters where a script has no spaces
  /// (2 for Chinese and Japanese, 3 for Thai and its neighbours).
  private static func tokens(_ s: String) -> Set<String> {
    var result = Set<String>(), run: [Character] = [], runSize = 0       // runSize 0: a spaced word
    func flush() {
      if !run.isEmpty {
        if runSize == 0 || run.count <= runSize { result.insert(String(run)) }
        else { for i in 0...(run.count - runSize) { result.insert(String(run[i..<(i + runSize)])) } }
      }
      run.removeAll(keepingCapacity: true)
    }
    for c in s.lowercased() {
      guard c.isLetter || c.isNumber || c == "'" || c == "’" else { flush(); continue }
      let size: Int
      switch c.unicodeScalars.first!.value {
      case 0x0E00...0x0FFF, 0x1000...0x109F, 0x1780...0x17FF: size = 3
      case 0x3040...0x30FF, 0x3400...0x9FFF, 0xF900...0xFAFF, 0xFF66...0xFF9F, 0x20000...0x3FFFF: size = 2
      default: size = 0
      }
      if size != runSize { flush(); runSize = size }
      run.append(c)
    }
    flush()
    return result
  }
}
