import AppKit
import ATCore
import NaturalLanguage
import SwiftUI

/// The page one writes on, chosen like a watch face. It supplies surface, type, metrics, caret, ruler or status line,
/// margin, panel frame and its look in the drawer. Window, toolbar, buttons, cards and sheets never change with it.
enum Paper: String, CaseIterable, Identifiable {
  case office, exercisebook, bluescreen, typewriter, onebit
  var id: String { rawValue }
  /// Pages offered in the picker, the View menu and Settings.
  static let offered = allCases

  var label: String {
    switch self {
    case .office: return "Word Processor"
    case .exercisebook: return "Exercise Book"
    case .bluescreen: return "Blue Screen"
    case .typewriter: return "Typewriter"
    case .onebit: return "One Bit"
    }
  }
  var memory: String {
    switch self {
    case .office: return "A white sheet and a ruler"
    case .exercisebook: return "Ruled lines and a red margin"
    case .bluescreen: return "Pale letters on deep blue"
    case .typewriter: return "A bell near the end of the line"
    case .onebit: return "Black, white and nothing between"
    }
  }
  var hasStatusLine: Bool { self == .office || self == .bluescreen }
  var hasRuler: Bool { self == .office }
  var corner: CGFloat { self == .bluescreen ? 12 : self == .exercisebook ? 6 : self == .onebit ? 0 : 2 }

  /// The voice of the writing itself, for quotes, last lines and labels.
  func voice(_ size: CGFloat, bold: Bool = false) -> Font { Font(voiceNS(size, bold: bold)) }
  func voiceNS(_ size: CGFloat, bold: Bool = false) -> NSFont {
    switch self {
    case .office: return bold ? Fonts.bold(Fonts.make(Fonts.own, size)) : Fonts.make(Fonts.own, size)
    case .bluescreen: return Fonts.make(bold ? "Menlo-Bold" : "Menlo-Regular", size * 0.84)
    case .onebit: return bold ? Fonts.bold(Fonts.make("Geneva", size * 0.84)) : Fonts.make("Geneva", size * 0.84)
    case .typewriter: return bold ? Fonts.bold(Fonts.make("Courier", size * 0.94)) : Fonts.make("Courier", size * 0.94)
    case .exercisebook: return Fonts.make(bold ? "Noteworthy-Bold" : "Noteworthy-Light", size * 0.98)
    }
  }

  /// Metrics of the page for one kind of writing.
  func text(kind: WorkKind, scale: Double, face: String) -> TextSpec {
    let script = kind == .screenplay
    var name: String, size: CGFloat, line: CGFloat, column: CGFloat
    switch self {
    case .office: (name, size, line, column) = script ? ("CourierNewPSMT", 17, 25, 620) : (Fonts.own, 18, 27, 612)
    case .exercisebook: (name, size, line, column) = script ? ("Noteworthy-Light", 19, 33, 610) : ("Noteworthy-Light", 20.5, 34, 600)
    case .bluescreen: (name, size, line, column) = ("Menlo-Regular", 16, 24, 656)
    case .typewriter: (name, size, line, column) = ("Courier", 18, 28, 650)
    case .onebit: (name, size, line, column) = script ? ("Monaco", 15, 24, 600) : ("Geneva", 15.5, 25, 590)
    }
    if !face.isEmpty, !script, NSFont(name: face, size: 12) != nil { name = face }
    size = (size * scale * 2).rounded() / 2; line = (line * scale).rounded(); column = min(680, (column * scale).rounded())
    let font = Fonts.make(name, size)
    let pads: NSEdgeInsets
    switch self {
    case .office: pads = NSEdgeInsets(top: 60, left: 64, bottom: 72, right: 64)
    case .exercisebook: pads = NSEdgeInsets(top: line * 2 + 12, left: 86, bottom: line * 2, right: 34)
    case .bluescreen: pads = NSEdgeInsets(top: 32, left: 44, bottom: 40, right: 44)
    case .typewriter: pads = NSEdgeInsets(top: line * 2, left: 60, bottom: line * 2, right: 60)
    case .onebit: pads = NSEdgeInsets(top: 44, left: 52, bottom: 52, right: 52)
    }
    return TextSpec(paper: self, font: font, line: line, column: column, pads: pads, mono: font.isFixedPitch)
  }

  func colors(mood: String?, dark: Bool, strong: Bool = false) -> PageColors {
    let m = MoodColors(mood: mood, dark: dark)
    let glow = RGB(m.accent), lit = mood != nil
    var c = PageColors()
    // The room: Apple's soft greys, with no more than a hint of the story's own light once there is a panel.
    let plain = dark ? RGB(hex: 0x1A1A1C) : RGB(hex: 0xE9E9EC)
    c.room = lit ? plain.mix(glow, dark ? 0.035 : 0.045) : plain
    switch self {
    case .office: c.page = dark ? RGB(hex: 0x2A2A2D) : .white; c.ink = dark ? RGB(hex: 0xECECEA) : RGB(hex: 0x141414)
      c.rule = dark ? RGB(hex: 0x5C5C61) : RGB(hex: 0xB9B9BE)
    case .exercisebook: c.page = dark ? RGB(hex: 0x232A31) : RGB(hex: 0xFCFDFF); c.ink = dark ? RGB(hex: 0xDDE5EC) : RGB(hex: 0x1D2B50)
      c.rule = dark ? RGB(hex: 0x3B4C5C) : RGB(hex: 0xBCD3E8); c.margin = dark ? RGB(hex: 0xA9525A) : RGB(hex: 0xEE8286)
    case .bluescreen: c.page = dark ? RGB(hex: 0x0B1A86) : RGB(hex: 0x1022A6); c.ink = RGB(hex: 0xD5D9E6); c.bright = .white; c.rule = RGB(hex: 0x5C6FDD)
    case .typewriter: c.page = dark ? RGB(hex: 0x2C2D2E) : RGB(hex: 0xF8F8F5); c.ink = dark ? RGB(hex: 0xE4E2DA) : RGB(hex: 0x1C1C22)
      c.rule = dark ? RGB(hex: 0x8C8C88) : RGB(hex: 0x9C9C98)
    case .onebit: c.page = dark ? .black : .white; c.ink = dark ? .white : .black; c.rule = c.ink
    }
    let on: RGB = RGB.white.contrast(c.room) > RGB.black.contrast(c.room) ? .white : .black
    c.roomInk = on.mix(c.room, 0.1).readable(on: c.room, 7)
    c.roomFaint = on.mix(c.room, 0.4).readable(on: c.room, 4.6)
    c.roomAccent = glow.readable(on: c.room, 4.6)
    c.ink = c.ink.readable(on: c.page, 7)
    c.faint = self == .onebit ? c.ink : c.ink.mix(c.page, 0.42).readable(on: c.page, 4.6)
    c.accent = self == .onebit ? c.ink : (lit ? glow : dark || self == .bluescreen ? RGB(hex: 0x7FB2FF) : RGB(hex: 0x0A60D0)).readable(on: c.page, 4.6)
    if strong {   // Increase Contrast: quiet words as dark as the others need to be, lines one can see.
      c.roomInk = on; c.roomFaint = c.roomFaint.readable(on: c.room, 7); c.roomAccent = c.roomAccent.readable(on: c.room, 7)
      c.faint = c.faint.readable(on: c.page, 7); c.accent = c.accent.readable(on: c.page, 7); c.rule = c.rule.readable(on: c.page, 3); c.margin = c.margin.readable(on: c.page, 3)
    }
    if self != .bluescreen { c.bright = c.ink }
    if self != .exercisebook { c.margin = c.accent }
    c.body = self == .typewriter ? (lit ? RGB(hex: 0x1B1C1E).mix(glow, 0.08) : RGB(hex: 0x1D1E20)) : lit ? glow.mix(dark ? .black : .white, dark ? 0.45 : 0.12) : RGB(hex: 0x3E6A86)
    return c
  }
}

/// How the page sets text. Every line on every page is exactly `line` tall, whatever the script.
struct TextSpec {
  var paper: Paper
  var font: NSFont
  var line: CGFloat
  var column: CGFloat
  var pads: NSEdgeInsets
  var mono: Bool
  var isHand: Bool { font.fontName.hasPrefix("Noteworthy") }
  var bold: NSFont { isHand ? Fonts.make("Noteworthy-Bold", font.pointSize) : Fonts.bold(font) }
  var italic: NSFont { Fonts.italic(font) }
  func heading(_ level: Int) -> NSFont {
    if mono { return bold }
    let k: CGFloat = level == 1 ? 1.35 : level == 2 ? 1.18 : 1.05
    return Fonts.sized(bold, min(font.pointSize * k, line * 0.88))
  }
  /// Distance from the top of a line to its baseline.
  var baseline: CGFloat {
    let a = font.ascender, d = -font.descender
    if paper == .exercisebook { return (line * 0.74).rounded() }
    return min(line - 5, ((line - a - d) / 2 + a).rounded())
  }
  /// Width of one typed column, for the ruler, paper guide and status line.
  var cell: CGFloat { max(4, ("0" as NSString).size(withAttributes: [.font: font]).width) }
}

/// Period faces for Latin, each followed by faces that suit the other scripts of the world.
/// Klee One and Nanum Pen Script (SIL Open Font License) ship with the app; everything else is part of macOS.
enum Fonts {
  /// Japanese and Chinese share characters but not their shapes, so the draft's own language decides which face comes first.
  enum Han: String { case japanese, chinese, traditional }
  static private(set) var han: Han = Locale.preferredLanguages.first { $0.hasPrefix("zh") || $0.hasPrefix("ja") }.map { $0.hasPrefix("ja") ? .japanese : $0.contains("Hant") ? .traditional : .chinese } ?? .japanese

  /// Reads the language of a draft. Returns true when the faces have to change.
  static func read(_ text: String) -> Bool {
    let sample = text.unicodeScalars.lazy.filter { $0.value > 0x2E7F }.prefix(4000)
    guard sample.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) else { return false }
    let now: Han
    if sample.contains(where: { (0x3040...0x30FF).contains($0.value) }) { now = .japanese } else {
      let r = NLLanguageRecognizer(); r.languageConstraints = [.simplifiedChinese, .traditionalChinese]
      r.processString(String(String.UnicodeScalarView(sample)))
      now = r.dominantLanguage == .traditionalChinese ? .traditional : .chinese
    }
    defer { han = now }
    return now != han
  }

  /// The app's own typeface once it is in Resources/Fonts, and Charter until then.
  static let own = NSFont(name: "AndThen-Regular", size: 12) != nil ? "AndThen-Regular" : "Charter-Roman"

  /// A bare `swift build` has no bundle to carry the two shipped faces, so they are registered from the source tree.
  static func registerShipped() {
    guard ["KleeOne-Regular", "NanumPen-Regular", "AndThen-Regular"].contains(where: { NSFont(name: $0, size: 12) == nil }) else { return }
    let places = [Bundle.main.resourceURL?.appendingPathComponent("Fonts"), URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Fonts").standardizedFileURL].compactMap { $0 }
    for p in places {
      let f = ((try? FileManager.default.contentsOfDirectory(at: p, includingPropertiesForKeys: nil)) ?? []).filter { ["ttf", "otf"].contains($0.pathExtension.lowercased()) }
      if !f.isEmpty { CTFontManagerRegisterFontURLs(f as CFArray, .process, true, nil); return }
    }
  }

  /// Faces a Mac may have only after downloading them. Asking for one that is not there makes macOS offer the download and holds the app until it is answered, so they are looked up in the list first.
  private static let fetched: Set = ["HanziPenSC-W3", "HanziPenTC-W3"]
  static func onThisMac(_ name: String) -> Bool { (CTFontManagerCopyAvailablePostScriptNames() as? [String])?.contains(name) == true }

  private static var cache: [String: NSFont] = [:]
  static func make(_ name: String, _ size: CGFloat) -> NSFont {
    let key = "\(name)|\(size)|\(han.rawValue)"
    if let f = cache[key] { return f }
    guard let base = NSFont(name: name, size: size) else { NSLog("And Then: the font %@ is missing", name); return .systemFont(ofSize: size) }
    let serif = name.hasPrefix("AndThen") || name.hasPrefix("Times") || name.hasPrefix("Georgia") || name.hasPrefix("Charter") || name.hasPrefix("NewYork"), hand = name.hasPrefix("Noteworthy"), heavy = name.hasSuffix("Bold")
    let ja = hand ? [heavy ? "KleeOne-SemiBold" : "KleeOne-Regular"] : serif ? ["HiraMinProN-W3"] : ["HiraginoSans-W3"]
    let sc = hand ? ["HanziPenSC-W3", "PingFangSC-Light"] : serif ? ["STSongti-SC-Regular"] : ["PingFangSC-Regular"]
    let tc = hand ? ["HanziPenTC-W3", "PingFangTC-Light"] : serif ? ["STSongti-TC-Regular"] : ["PingFangTC-Regular"]
    let shared = han == .japanese ? ja + sc : han == .chinese ? sc + tc + ja : tc + sc + ja
    let korean = hand ? "NanumPen-Regular" : serif ? "AppleMyungjo" : "AppleSDGothicNeo-Regular"
    let set = ["GeezaPro", serif ? "TimesNewRomanPSMT" : "ArialHebrew", hand ? "KohinoorDevanagari-Light" : "KohinoorDevanagari-Regular"] + shared + [korean, hand ? "Thonburi-Light" : "Thonburi"]
    let cascade = set.filter { $0 != name && (!fetched.contains($0) || onThisMac($0)) && NSFont(name: $0, size: size) != nil }.map { NSFontDescriptor(name: $0, size: 0) }
    let f = NSFont(descriptor: base.fontDescriptor.addingAttributes([.cascadeList: cascade]), size: size) ?? base
    cache[key] = f
    return f
  }
  static func bold(_ f: NSFont) -> NSFont { NSFontManager.shared.convert(f, toHaveTrait: .boldFontMask) }
  static func italic(_ f: NSFont) -> NSFont {
    let i = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask)
    if i.fontDescriptor.symbolicTraits.contains(.italic) { return i }
    // No slanted cut: lean the upright one.
    return NSFont(descriptor: f.fontDescriptor.withMatrix(AffineTransform(m11: 1, m12: 0, m21: 0.2, m22: 1, tX: 0, tY: 0)), size: f.pointSize) ?? f
  }
  static func sized(_ f: NSFont, _ s: CGFloat) -> NSFont { NSFontManager.shared.convert(f, toSize: s) }
}
