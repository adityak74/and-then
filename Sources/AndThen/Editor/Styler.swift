import AppKit
import ATCore

extension NSAttributedString.Key {
  /// Which colour of the page a run is painted with; resolved while drawing, so light can change without touching the text.
  static let role = NSAttributedString.Key("andthen.role")
  /// Meant to be bold. A face without a bold cut gets a little more ink while drawing.
  static let heavy = NSAttributedString.Key("andthen.heavy")
}
enum Role: Int { case ink, faint, accent, bright, mark }

/// Light styling for Markdown and Fountain. Only ever sets attributes on the lines it is given; never changes a character.
struct Styler {
  var spec: TextSpec
  var kind: WorkKind

  private let base: NSParagraphStyle = {
    let p = NSMutableParagraphStyle(); p.baseWritingDirection = .natural; p.alignment = .natural; p.lineBreakMode = .byWordWrapping; return p
  }()
  init(spec: TextSpec, kind: WorkKind) { self.spec = spec; self.kind = kind }

  var typing: [NSAttributedString.Key: Any] { [.font: spec.font, .paragraphStyle: base, .foregroundColor: NSColor.black, .role: Role.ink.rawValue] }

  /// The whole lines that need another look after an edit. A screenplay line depends on its neighbours, so its block comes along.
  func reach(_ edited: NSRange, in s: NSString) -> NSRange {
    var r = s.paragraphRange(for: edited)
    guard kind == .screenplay else { return r }
    for _ in 0..<12 where r.location > 0 {
      let p = s.paragraphRange(for: NSRange(location: r.location - 1, length: 0))
      if Styler.blank(s, p) { break }
      r = NSUnionRange(r, p)
    }
    for _ in 0..<12 where NSMaxRange(r) < s.length {
      let n = s.paragraphRange(for: NSRange(location: NSMaxRange(r), length: 0))
      if Styler.blank(s, n) { break }
      r = NSUnionRange(r, n)
    }
    if r.location > 0 { r = NSUnionRange(r, s.paragraphRange(for: NSRange(location: r.location - 1, length: 0))) }
    return r
  }
  static func blank(_ s: NSString, _ r: NSRange) -> Bool { s.substring(with: r).allSatisfy(\.isWhitespace) }

  func style(_ t: NSTextStorage, _ range: NSRange) {
    guard range.length > 0 else { return }
    t.addAttributes(typing, range: range)
    let s = t.mutableString, end = min(NSMaxRange(range), s.length)
    var i = range.location, previousBlank = true, inDialogue = false
    if kind == .screenplay, i > 0 { previousBlank = Styler.blank(s, s.paragraphRange(for: NSRange(location: i - 1, length: 0))) }
    while i < end {
      let p = s.paragraphRange(for: NSRange(location: i, length: 0))
      if kind == .screenplay { fountain(t, s, p, &previousBlank, &inDialogue) } else { markdown(t, s, p) }
      turn(t, s, p)
      i = NSMaxRange(p)
    }
  }

  /// Each paragraph runs the way its own first letter does; an empty one follows the paragraph before it.
  private func turn(_ t: NSTextStorage, _ s: NSString, _ p: NSRange) {
    var way = Styler.rtl(s, p)
    if way == nil, p.location > 0 { way = (t.attribute(.paragraphStyle, at: p.location - 1, effectiveRange: nil) as? NSParagraphStyle)?.baseWritingDirection == .rightToLeft }
    guard way == true else { return }
    t.enumerateAttribute(.paragraphStyle, in: p) { v, r, _ in
      let q = ((v as? NSParagraphStyle) ?? base).mutableCopy() as! NSMutableParagraphStyle
      q.baseWritingDirection = .rightToLeft; if q.alignment == .natural || q.alignment == .left { q.alignment = .right }
      t.addAttribute(.paragraphStyle, value: q, range: r)
    }
  }
  /// True for right to left, false for left to right, nil when there is no letter to go by.
  static func rtl(_ s: NSString, _ r: NSRange) -> Bool? {
    for i in r.location..<min(NSMaxRange(r), r.location + 200) {
      let c = s.character(at: i)
      if (0x0590...0x08FF).contains(c) || (0xFB1D...0xFEFC).contains(c) { return true }
      if (0xD800...0xDFFF).contains(c) || UnicodeScalar(c).map({ $0.properties.isAlphabetic }) == true { return false }
    }
    return nil
  }
  static func rtl(_ t: String) -> Bool { rtl(t as NSString, NSRange(location: 0, length: (t as NSString).length)) ?? false }

  // MARK: Markdown

  // Letters may not touch the outside of a mark, except in scripts that write without spaces.
  private static let inline: [(NSRegularExpression, Int)] = [
    (try! NSRegularExpression(pattern: #"(?<![\\*[\w--[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}ー]]])(\*\*\*)(?=[^\s*])(.+?)(?<=[^\s*])\1(?![*[\w--[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}ー]]])"#), 4),
    (try! NSRegularExpression(pattern: #"(?<![\\*[\w--[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}ー]]])(\*\*|__)(?=[^\s*])(.+?)(?<=\S)\1(?![*[\w--[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}ー]]])"#), 0),
    (try! NSRegularExpression(pattern: #"(?<![\\*_[\w--[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}ー]]])([*_])(?![\s*_])(.+?)(?<![\s*_\\])\1(?![*_[\w--[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}ー]]])"#), 1),
    (try! NSRegularExpression(pattern: #"\[([^\]\n]+)\](\([^)\n]+\))"#), 2),
    (try! NSRegularExpression(pattern: #"`([^`\n]+)`"#), 3),
  ]
  private static let marks = CharacterSet(charactersIn: "*_[`")

  private func markdown(_ t: NSTextStorage, _ s: NSString, _ p: NSRange) {
    var first = p.location
    while first < NSMaxRange(p), s.character(at: first) == 32 || s.character(at: first) == 9 || s.character(at: first) == 10 { first += 1 }
    guard first < NSMaxRange(p) else { return }
    let c = s.character(at: first)
    if c == 35 { // #
      var n = 0
      while first + n < NSMaxRange(p), s.character(at: first + n) == 35 { n += 1 }
      if n <= 6, first + n < NSMaxRange(p), s.character(at: first + n) == 32 {
        t.addAttributes([.font: spec.heading(n), .role: Role.bright.rawValue, .heavy: true], range: p)
        t.addAttribute(.role, value: Role.mark.rawValue, range: NSRange(location: first, length: n))
        return
      }
    }
    if c == 42 || c == 45, p.length < 16 { // * or -
      let l = s.substring(with: p).filter { !$0.isWhitespace }
      if l.count >= 3, l.allSatisfy({ $0 == "*" }) || l.allSatisfy({ $0 == "-" }) {
        t.addAttributes([.paragraphStyle: para { $0.alignment = .center }, .role: Role.faint.rawValue], range: p); return
      }
    }
    if c == 62 { // >
      t.addAttributes([.paragraphStyle: para { $0.firstLineHeadIndent = spec.line * 0.7; $0.headIndent = spec.line * 0.7 }, .font: spec.italic], range: p)
      t.addAttribute(.role, value: Role.mark.rawValue, range: NSRange(location: first, length: 1))
    }
    guard s.rangeOfCharacter(from: Styler.marks, options: [], range: p).length > 0 else { return }
    let line = s.substring(with: p), all = NSRange(location: 0, length: p.length)
    for (re, what) in Styler.inline {
      re.enumerateMatches(in: line, range: all) { m, _, _ in
        guard let m else { return }
        func at(_ i: Int) -> NSRange { var r = m.range(at: i); r.location += p.location; return r }
        func dim(_ r: NSRange) { t.addAttribute(.role, value: Role.mark.rawValue, range: r) }
        let full = at(0)
        switch what {
        case 0, 1, 4:
          let k = m.range(at: 1).length, inner = at(2)
          t.enumerateAttribute(.font, in: inner) { v, r, _ in
            if let f = v as? NSFont { t.addAttribute(.font, value: what == 1 ? Fonts.italic(f) : what == 4 ? Fonts.italic(Fonts.bold(f)) : f.fontName == spec.font.fontName ? spec.bold : Fonts.bold(f), range: r) }
          }
          if what != 1 { t.addAttributes([.role: Role.bright.rawValue, .heavy: true], range: inner) }
          dim(NSRange(location: full.location, length: k)); dim(NSRange(location: NSMaxRange(full) - k, length: k))
        case 2:
          t.addAttribute(.role, value: Role.accent.rawValue, range: at(1))
          dim(at(2)); dim(NSRange(location: full.location, length: 1)); dim(NSRange(location: NSMaxRange(at(1)), length: 1))
        default:
          t.addAttribute(.font, value: Fonts.make("Menlo-Regular", spec.font.pointSize * 0.86), range: at(1))
          dim(NSRange(location: full.location, length: 1)); dim(NSRange(location: NSMaxRange(full) - 1, length: 1))
        }
      }
    }
  }

  // MARK: Fountain

  private static let scene = try! NSRegularExpression(pattern: #"^(\.(?=[^.])|(INT|EXT|EST|INT\.?/EXT|I/E)[. ])"#, options: [.caseInsensitive])
  private func fountain(_ t: NSTextStorage, _ s: NSString, _ p: NSRange, _ previousBlank: inout Bool, _ inDialogue: inout Bool) {
    let line = s.substring(with: p).trimmingCharacters(in: .whitespacesAndNewlines)
    if line.isEmpty { previousBlank = true; inDialogue = false; return }
    defer { previousBlank = false }
    let em = spec.cell, room = spec.column
    let whole = NSRange(location: 0, length: (line as NSString).length)
    if line.hasPrefix("#") || line.hasPrefix("=") { t.addAttributes([.font: line.hasPrefix("#") ? spec.bold : spec.italic, .role: Role.faint.rawValue], range: p); return }
    if Styler.scene.firstMatch(in: line, range: whole) != nil { t.addAttributes([.font: spec.bold, .role: Role.bright.rawValue, .heavy: true], range: p); inDialogue = false; return }
    if line.hasPrefix(">"), line.hasSuffix("<") { t.addAttribute(.paragraphStyle, value: para { $0.alignment = .center }, range: p); return }
    let caps = line.contains(where: \.isUppercase) && !line.contains(where: \.isLowercase)
    if line.hasPrefix(">") || (previousBlank && caps && line.hasSuffix("TO:")) { t.addAttribute(.paragraphStyle, value: para { $0.alignment = .right }, range: p); return }
    if inDialogue {
      let left = min(line.hasPrefix("(") ? em * 16 : em * 10, room * 0.26), right = min(em * 12, room * 0.2)
      t.addAttribute(.paragraphStyle, value: para { $0.firstLineHeadIndent = left; $0.headIndent = left; $0.tailIndent = -right }, range: p)
      return
    }
    let nextStart = NSMaxRange(p)
    let next = nextStart < s.length && !Styler.blank(s, s.paragraphRange(for: NSRange(location: nextStart, length: 0)))
    if previousBlank, line.hasPrefix("@") || (caps && line.count < 45), next {
      let left = min(em * 22, room * 0.36)
      t.addAttributes([.paragraphStyle: para { $0.firstLineHeadIndent = left; $0.headIndent = left }, .role: Role.bright.rawValue], range: p)
      inDialogue = true
    }
  }

  private func para(_ f: (NSMutableParagraphStyle) -> Void) -> NSParagraphStyle { let p = base.mutableCopy() as! NSMutableParagraphStyle; f(p); return p }
}
