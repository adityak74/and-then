import ATCore
import SwiftUI

/// The ruler along the top of the white sheet: margins, tab stops, and where the caret stands.
struct Ruler: View {
  let colors: PageColors, sheet: ClosedRange<CGFloat>, text: ClosedRange<CGFloat>, caret: CGFloat?
  var body: some View {
    Canvas(rendersAsynchronously: false) { x, size in
      let w = text.upperBound - text.lowerBound, metric = Locale.current.measurementSystem != .us
      let unit = w / (metric ? 16 : 6.5), parts = metric ? 2 : 8
      let bar = CGRect(x: sheet.lowerBound, y: 3, width: sheet.upperBound - sheet.lowerBound, height: size.height - 6)
      x.fill(Path(bar), with: .color(colors.page.mix(colors.rule, 0.34).color))
      x.fill(Path(CGRect(x: text.lowerBound, y: bar.minY, width: w, height: bar.height)), with: .color(colors.page.color))
      let ink = colors.faint.color, mid = bar.midY
      var i = 0
      while CGFloat(i) * unit / CGFloat(parts) <= w + 0.5 {
        let at = text.lowerBound + CGFloat(i) * unit / CGFloat(parts)
        if i % parts == 0 {
          if i > 0, at < text.upperBound - 8 { x.draw(Text("\(i / parts)").font(.system(size: 9)).foregroundColor(colors.faint.color), at: CGPoint(x: at, y: mid)) }
        } else {
          let h: CGFloat = i % (parts / 2) == 0 ? 6 : 3
          x.fill(Path(CGRect(x: at.rounded() , y: mid - h / 2, width: 0.5, height: h)), with: .color(ink))
        }
        // A tab stop at every half unit.
        if i > 0, parts == 8, i % 4 == 0 { x.fill(Path(CGRect(x: at, y: bar.maxY - 3, width: 0.5, height: 3)), with: .color(ink)) }
        i += 1
      }
      for (at, down) in [(text.lowerBound, true), (text.lowerBound, false), (text.upperBound, false)] {
        var p = Path()
        if down { p.move(to: CGPoint(x: at - 4, y: bar.minY)); p.addLine(to: CGPoint(x: at + 4, y: bar.minY)); p.addLine(to: CGPoint(x: at, y: bar.minY + 5)) }
        else { p.move(to: CGPoint(x: at - 4, y: bar.maxY)); p.addLine(to: CGPoint(x: at + 4, y: bar.maxY)); p.addLine(to: CGPoint(x: at, y: bar.maxY - 5)) }
        p.closeSubpath(); x.fill(p, with: .color(colors.ink.mix(colors.page, 0.35).color))
      }
      if let c = caret { x.fill(Path(CGRect(x: c - 0.5, y: bar.minY, width: 1, height: bar.height)), with: .color(colors.accent.color)) }
      x.stroke(Path(bar.insetBy(dx: 0.25, dy: 0.25)), with: .color(colors.rule.color.opacity(0.7)), lineWidth: 0.5)
    }.accessibilityHidden(true)
  }
}

/// The dark roller the typed sheet rises from, with a scale of columns along the paper guide.
struct Platen: View {
  let colors: PageColors, sheet: ClosedRange<CGFloat>, text: CGFloat, cell: CGFloat, columns: Int, caret: CGFloat?
  static let height: CGFloat = 58
  var body: some View {
    Canvas { x, size in
      let guide = CGRect(x: sheet.lowerBound - 12, y: 0, width: sheet.upperBound - sheet.lowerBound + 24, height: 16)
      let roller = CGRect(x: max(14, sheet.lowerBound - 34), y: 14, width: min(size.width - 28, sheet.upperBound - sheet.lowerBound + 68), height: 40)
      // Knobs, then the roller, lit from above.
      let knob = colors.body.mix(.white, 0.16)
      for k in [CGRect(x: roller.minX - 11, y: roller.minY + 7, width: 16, height: 26), CGRect(x: roller.maxX - 5, y: roller.minY + 7, width: 16, height: 26)] {
        x.fill(Path(roundedRect: k, cornerRadius: 4), with: .linearGradient(Gradient(colors: [knob.mix(.white, 0.14).color, knob.mix(.black, 0.5).color]), startPoint: k.origin, endPoint: CGPoint(x: k.minX, y: k.maxY)))
      }
      var s = x; s.addFilter(.shadow(color: .black.opacity(0.3), radius: 9, y: 5))
      s.fill(Path(roundedRect: roller, cornerRadius: 9), with: .linearGradient(Gradient(stops: [.init(color: colors.body.mix(.white, 0.05).color, location: 0), .init(color: colors.body.mix(.white, 0.27).color, location: 0.24), .init(color: colors.body.color, location: 0.58), .init(color: colors.body.mix(.black, 0.5).color, location: 1)]), startPoint: roller.origin, endPoint: CGPoint(x: roller.minX, y: roller.maxY)))
      let steel = colors.isDark ? RGB(hex: 0x8E8F8D) : colors.body.mix(.white, 0.72)
      x.fill(Path(roundedRect: guide, cornerRadius: 3), with: .linearGradient(Gradient(colors: [steel.mix(.white, colors.isDark ? 0.12 : 0.4).color, steel.color]), startPoint: guide.origin, endPoint: CGPoint(x: guide.minX, y: guide.maxY)))
      let mark = RGB(hex: 0x26282A).color
      for i in 0...max(1, columns) {
        let at = text + CGFloat(i) * cell
        x.fill(Path(CGRect(x: at, y: guide.minY, width: 0.5, height: i % 10 == 0 ? 6 : i % 5 == 0 ? 4 : 2.5)), with: .color(mark))
        if i % 10 == 0 { x.draw(Text("\(i)").font(.system(size: 8, weight: .medium)).foregroundColor(mark), at: CGPoint(x: at, y: guide.maxY - 5)) }
      }
      if let c = caret {
        var p = Path(); p.move(to: CGPoint(x: c - 4, y: guide.maxY + 1)); p.addLine(to: CGPoint(x: c + 4, y: guide.maxY + 1)); p.addLine(to: CGPoint(x: c, y: guide.maxY - 5)); p.closeSubpath()
        x.fill(p, with: .color(RGB(hex: 0xC8321E).color))
      }
    }.frame(height: Platen.height).accessibilityHidden(true)
  }
}

/// The page surface as a SwiftUI view.
struct SurfaceView: View {
  let paper: Paper, spec: TextSpec, colors: PageColors, frame: SheetFrame
  @Environment(\.displayScale) private var scale
  var body: some View {
    Canvas { x, size in x.withCGContext { Surface.draw(paper, spec: spec, colors: colors, frame: frame, dirty: CGRect(origin: .zero, size: size), scale: scale, in: $0) } }.accessibilityHidden(true)
  }
}

/// A live little page: the real surface, the real type, a line being written.
struct PagePreview: View {
  let paper: Paper
  var live = true
  @Environment(\.colorScheme) private var scheme
  @State private var began = Date()
  static let size = CGSize(width: 760, height: 480)
  private static let sample = "The kettle had been on for an hour before Mara noticed the second cup. She had put it there herself, the way she always did in October."
  var body: some View {
    let dark = scheme == .dark, colors = paper.colors(mood: nil, dark: dark, strong: Palette.strong), spec = paper.text(kind: .story, scale: 1.1, face: "")
    let top: CGFloat = paper == .typewriter ? 90 : paper.hasRuler ? 48 : 30
    let col: CGFloat = 520, w = col + spec.pads.left * 0.8 + spec.pads.right * 0.8, x = (PagePreview.size.width - w) / 2
    let f = SheetFrame(sheet: CGRect(x: x, y: top, width: w, height: 900), textX: x + spec.pads.left * 0.8, textY: top + (paper == .exercisebook ? spec.line * 2 : 40), column: col)
    let lines = PagePreview.wrap(PagePreview.sample, spec.font, col)
    TimelineView(.animation(minimumInterval: 1 / 12, paused: !live || Motion.still)) { t in
      let total = lines.map(\.count).reduce(0, +), age = t.date.timeIntervalSince(began)
      let shown = !live || Motion.still ? total : min(total, 38 + Int(age.truncatingRemainder(dividingBy: 14) * 13)), on = Motion.still || !live || Int(age * 1.8) % 2 == 0 || shown < total
      ZStack(alignment: .topLeading) {
        colors.room.color
        Canvas { x, size in
          x.withCGContext { c in
            let lift = paper == .typewriter ? CGFloat(PagePreview.row(lines, shown).0) * spec.line : 0
            var g = f; g.sheet.origin.y += paper == .typewriter ? 170 - lift : 0; g.textY += paper == .typewriter ? 170 - lift : 0
            Surface.draw(paper, spec: spec, colors: colors, frame: g, dirty: CGRect(origin: .zero, size: size), scale: 2, in: c)
            var left = shown
            c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            for (i, l) in lines.enumerated() {
              let part = String(l.prefix(max(0, left))); left -= l.count
              if part.isEmpty { break }
              let y = g.textY + CGFloat(i) * spec.line + spec.baseline
              let line = CTLineCreateWithAttributedString(NSAttributedString(string: part, attributes: [.font: spec.font, .foregroundColor: colors.ink.ns]))
              c.textPosition = CGPoint(x: g.textX, y: y); CTLineDraw(line, c)
              if left <= 0 {
                let cx = g.textX + CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) + 1
                if on { c.setFillColor((paper == .bluescreen || paper == .onebit ? colors.ink : colors.accent).cg); c.fill(paper == .bluescreen ? CGRect(x: cx, y: y - spec.baseline + 2, width: spec.cell, height: spec.line - 4) : CGRect(x: cx, y: y - spec.font.capHeight * 1.3, width: 2, height: spec.font.capHeight * 1.6)) }
              }
            }
          }
        }
        if paper.hasRuler { Ruler(colors: colors, sheet: x...(x + w), text: f.textX...(f.textX + col), caret: nil).frame(height: 24).offset(y: 14) }
        if paper == .typewriter {
          Rectangle().fill(colors.room.color).frame(height: 200).offset(y: 350)
          Platen(colors: colors, sheet: x...(x + w), text: f.textX, cell: spec.cell, columns: Int(col / spec.cell), caret: nil).offset(y: 344)
        }
        if paper == .bluescreen { Text("Mara and the kettle     Line 3     Column 21").font(Font(Fonts.make("Menlo-Regular", 13))).foregroundStyle(colors.roomFaint.color).padding(.horizontal, x).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8).background(colors.room.color).offset(y: PagePreview.size.height - 32) }
      }
    }
    .frame(width: PagePreview.size.width, height: PagePreview.size.height).clipped()
    .accessibilityElement().accessibilityLabel("\(paper.label). \(paper.memory)")
  }
  private static func row(_ l: [String], _ n: Int) -> (Int, Int) { var k = n; for (i, s) in l.enumerated() { if k <= s.count { return (i, k) }; k -= s.count }; return (l.count - 1, 0) }
  private static func wrap(_ s: String, _ f: NSFont, _ w: CGFloat) -> [String] {
    let a = NSAttributedString(string: s, attributes: [.font: f]), t = CTTypesetterCreateWithAttributedString(a); var i = 0, out: [String] = []
    while i < a.length { let n = CTTypesetterSuggestLineBreak(t, i, Double(w)); out.append((s as NSString).substring(with: NSRange(location: i, length: n))); i += n }
    return out
  }
}
