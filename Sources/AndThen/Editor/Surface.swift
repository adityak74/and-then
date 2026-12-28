import AppKit

/// Where the sheet sits inside whatever view is drawing it.
struct SheetFrame: Equatable {
  var sheet: CGRect        // the whole sheet, in the drawing view's flipped coordinates
  var textX: CGFloat
  var textY: CGFloat
  var column: CGFloat
  var rtl = false
}

/// Draws each page's surface. Used by the editor and by the live previews, so what one chooses is what one gets.
enum Surface {
  static func draw(_ paper: Paper, spec: TextSpec, colors c: PageColors, frame f: SheetFrame, dirty: CGRect, scale: CGFloat, in ctx: CGContext) {
    let s = f.sheet
    guard s.intersects(dirty.insetBy(dx: -40, dy: -40)) else { return }
    ctx.saveGState(); defer { ctx.restoreGState() }
    // Only the visible slice of a very long sheet is ever painted.
    let slice = s.intersection(dirty.insetBy(dx: -60, dy: -60)), short = s.height < 4000
    let shape = CGPath(roundedRect: s, cornerWidth: min(paper.corner, s.width / 2), cornerHeight: min(paper.corner, s.height / 2), transform: nil)
    func fill(_ y: CGFloat, _ blur: CGFloat, _ a: CGFloat) {
      ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -y), blur: blur, color: CGColor(gray: 0, alpha: a)); ctx.setFillColor(c.page.cg)
      if short { ctx.addPath(shape); ctx.fillPath() } else { ctx.fill(CGRect(x: s.minX, y: slice.minY, width: s.width, height: slice.height)) }
      ctx.restoreGState()
    }
    switch paper {
    case .office, .typewriter: fill(1, 2, 0.16); fill(6, 22, 0.12)
    case .bluescreen: fill(8, 26, 0.2)
    case .exercisebook:
      fill(1, 3, 0.18); fill(6, 20, 0.12)
      let L = spec.line, base = f.textY + spec.baseline + 3
      if short { ctx.addPath(shape); ctx.clip() }
      ctx.setFillColor(c.rule.cg)
      var n = max(-1, ((slice.minY - base) / L).rounded(.down))
      while base + n * L < min(slice.maxY, s.maxY) { ctx.fill(CGRect(x: s.minX, y: snap(base + n * L, scale), width: s.width, height: 1)); n += 1 }
      ctx.setFillColor(c.margin.cg)
      ctx.fill(CGRect(x: snap(f.rtl ? f.textX + f.column + 14 : f.textX - 15, scale), y: slice.minY, width: 1, height: slice.height))
      // The stitched fold: a soft hollow and thread along the spine.
      let spine = f.rtl ? s.maxX : s.minX, d: CGFloat = f.rtl ? -1 : 1
      let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [CGColor(gray: 0, alpha: 0.12), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 1])!
      ctx.saveGState(); ctx.clip(to: CGRect(x: min(spine, spine + 18 * d), y: slice.minY, width: 18, height: slice.height))
      ctx.drawLinearGradient(g, start: CGPoint(x: spine, y: 0), end: CGPoint(x: spine + 18 * d, y: 0), options: []); ctx.restoreGState()
      ctx.setStrokeColor(c.ink.mix(c.page, 0.6).cg); ctx.setLineWidth(1.2); ctx.setLineCap(.round)
      var y = s.minY + 24 + max(0, ((slice.minY - s.minY - 24) / 34).rounded(.down)) * 34
      while y < min(slice.maxY, s.maxY - 14) { ctx.move(to: CGPoint(x: spine + 7 * d, y: y)); ctx.addLine(to: CGPoint(x: spine + 7 * d, y: y + 12)); y += 34 }
      ctx.strokePath()
    case .onebit:
      // A hard dithered shadow, then a hairline frame, each on whole points so every dot is square.
      let r = CGRect(x: s.minX.rounded(), y: s.minY.rounded(), width: s.width.rounded(), height: s.height.rounded()), near = dirty.insetBy(dx: -4, dy: -4)
      dither(ctx, CGRect(x: r.maxX, y: r.minY + 6, width: 6, height: r.height), c.ink, level: 2, clip: dirty)
      dither(ctx, CGRect(x: r.minX + 6, y: r.maxY, width: r.width - 6, height: 6), c.ink, level: 2, clip: dirty)
      ctx.setFillColor(c.page.cg); ctx.fill(r.intersection(near))
      ctx.setFillColor(c.ink.cg)
      for e in [CGRect(x: r.minX, y: r.minY, width: r.width, height: 1), CGRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1),
                CGRect(x: r.minX, y: r.minY, width: 1, height: r.height), CGRect(x: r.maxX - 1, y: r.minY, width: 1, height: r.height)] where e.intersects(near) { ctx.fill(e.intersection(near)) }
    }
  }

  static func snap(_ v: CGFloat, _ scale: CGFloat) -> CGFloat { (v * scale).rounded() / scale }

  /// Ordered dither at one dot per point. `level` is how many of the 4 dots in each 2x2 cell are ink.
  static func dither(_ ctx: CGContext, _ rect: CGRect, _ ink: RGB, level: Int, clip: CGRect) {
    let r = rect.intersection(clip.insetBy(dx: -2, dy: -2))
    guard !r.isEmpty, let tile = tiles(ink, level) else { return }
    ctx.saveGState(); ctx.clip(to: r); ctx.interpolationQuality = .none
    ctx.draw(tile, in: CGRect(x: 0, y: 0, width: 8, height: 8), byTiling: true)
    ctx.restoreGState()
  }
  private static var cache: [String: CGImage] = [:]
  private static func tiles(_ c: RGB, _ level: Int) -> CGImage? {
    let key = "\(c)\(level)"
    if let i = cache[key] { return i }
    let order = [0, 3, 2, 1]
    guard let x = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    x.setFillColor(c.cg)
    for i in 0..<64 where order.firstIndex(of: (i % 8 % 2) + 2 * (i / 8 % 2))! < level { x.fill(CGRect(x: i % 8, y: i / 8, width: 1, height: 1)) }
    cache[key] = x.makeImage()
    return cache[key]
  }
}
