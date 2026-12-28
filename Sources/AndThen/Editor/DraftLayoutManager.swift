import AppKit

/// Sets every line to the same height and paints glyphs with the page's current colours.
final class DraftLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
  var line: CGFloat = 28, baseline: CGFloat = 20
  var colors = PageColors()
  var selection = RGB.white
  /// The typed page varies its ink very slightly, but only for unjoined Latin type set in this face.
  var unevenFace: String?
  /// Characters to keep at full strength in focus mode; everything else is dimmed.
  var focus: NSRange?
  var onLaidOut: (() -> Void)?
  /// The characters the running edit really changed. The text view puts the caret after this range, so it must not be the wider one that was only restyled.
  var typed: NSRange?
  private var dim = false

  override init() { super.init(); delegate = self; allowsNonContiguousLayout = false; backgroundLayoutEnabled = true; usesFontLeading = false }
  required init?(coder: NSCoder) { fatalError() }

  func layoutManager(_ lm: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<NSRect>, lineFragmentUsedRect used: UnsafeMutablePointer<NSRect>,
                     baselineOffset: UnsafeMutablePointer<CGFloat>, in container: NSTextContainer, forGlyphRange range: NSRange) -> Bool {
    rect.pointee.size.height = line; used.pointee.size.height = line; used.pointee.origin.y = rect.pointee.origin.y
    baselineOffset.pointee = baseline
    return true
  }
  func layoutManager(_ lm: NSLayoutManager, didCompleteLayoutFor c: NSTextContainer?, atEnd: Bool) { if atEnd { onLaidOut?() } }
  override func setExtraLineFragmentRect(_ r: NSRect, usedRect u: NSRect, textContainer: NSTextContainer) {
    var a = r, b = u
    a.size.height = line; b.size.height = line
    super.setExtraLineFragmentRect(a, usedRect: b, textContainer: textContainer)
  }

  override func processEditing(for s: NSTextStorage, edited mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int, invalidatedRange: NSRange) {
    super.processEditing(for: s, edited: mask, range: typed ?? range, changeInLength: delta, invalidatedRange: NSUnionRange(invalidatedRange, range))
    typed = nil
  }

  /// Without the cursor on the page the system paints selections grey, and pale letters on it cannot be read. Ours stay the page's own.
  override func fillBackgroundRectArray(_ r: UnsafePointer<NSRect>, count n: Int, forCharacterRange c: NSRange, color: NSColor) {
    selection.ns.set(); super.fillBackgroundRectArray(r, count: n, forCharacterRange: c, color: selection.ns)
  }

  override func drawGlyphs(forGlyphRange r: NSRange, at origin: NSPoint) {
    guard let focus else { super.drawGlyphs(forGlyphRange: r, at: origin); return }
    let mid = NSIntersectionRange(r, glyphRange(forCharacterRange: focus, actualCharacterRange: nil))
    func part(_ a: Int, _ b: Int, _ d: Bool) { if b > a { dim = d; super.drawGlyphs(forGlyphRange: NSRange(location: a, length: b - a), at: origin); dim = false } }
    if mid.length == 0 { part(r.location, NSMaxRange(r), true); return }
    part(r.location, mid.location, true); part(NSMaxRange(mid), NSMaxRange(r), true); part(mid.location, NSMaxRange(mid), false)
  }

  override func showCGGlyphs(_ glyphs: UnsafePointer<CGGlyph>, positions: UnsafePointer<CGPoint>, count: Int, font: NSFont, textMatrix: CGAffineTransform,
                             attributes: [NSAttributedString.Key: Any], in ctx: CGContext) {
    var c: RGB
    switch Role(rawValue: attributes[.role] as? Int ?? 0) ?? .ink { case .ink: c = colors.ink; case .faint: c = colors.faint; case .accent: c = colors.accent; case .bright: c = colors.bright; case .mark: c = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? colors.faint : colors.ink.mix(colors.page, RGB.white.contrast(colors.page) > RGB.black.contrast(colors.page) ? 0.6 : 0.76) }
    if dim { c = c.mix(colors.page, 0.68) }
    ctx.setFillColor(c.cg)
    if attributes[.heavy] != nil, !font.fontDescriptor.symbolicTraits.contains(.bold) {
      ctx.saveGState(); defer { ctx.restoreGState() }
      ctx.setTextDrawingMode(.fillStroke); ctx.setStrokeColor(c.cg); ctx.setLineWidth(font.pointSize * 0.045); ctx.setLineJoin(.round)
      super.showCGGlyphs(glyphs, positions: positions, count: count, font: font, textMatrix: textMatrix, attributes: attributes, in: ctx); return
    }
    guard let face = unevenFace, font.fontName.hasPrefix(face), !dim else {
      super.showCGGlyphs(glyphs, positions: positions, count: count, font: font, textMatrix: textMatrix, attributes: attributes, in: ctx); return
    }
    // Each struck letter lands with its own weight: a hair more or less ink, a fraction of a point up or down.
    ctx.saveGState()
    ctx.setTextDrawingMode(.fillStroke)
    for i in 0..<count {
      var h = UInt32(truncatingIfNeeded: Int(positions[i].x * 8)) &* 2_654_435_761 ^ UInt32(glyphs[i]) &* 40_503 ^ UInt32(truncatingIfNeeded: Int(positions[i].y * 4)) &* 97_531
      h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
      let a = Double(h & 255) / 255, b = Double(h >> 8 & 255) / 255
      let ink = c.mix(colors.page, a * 0.14)
      ctx.setFillColor(ink.cg); ctx.setStrokeColor(ink.cg); ctx.setLineWidth(0.15 + 0.3 * b)
      var p = CGPoint(x: positions[i].x, y: positions[i].y + (b - 0.5) * 0.6), g = glyphs[i]
      super.showCGGlyphs(&g, positions: &p, count: 1, font: font, textMatrix: textMatrix, attributes: attributes, in: ctx)
    }
    ctx.restoreGState()
  }
}
