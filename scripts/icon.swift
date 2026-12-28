// Draws the icon: a comic page whose first panel is inked and whose next is an empty frame holding only a text caret.
// Usage: swift scripts/icon.swift <folder.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func color(_ hex: UInt32) -> CGColor { CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1) }
let paper = color(0xF6EFDF), ink = color(0x14141C), night = color(0x26324F), lamp = color(0xF3B23E), red = color(0xE2412B)

/// Units are 1024ths of the canvas, y up. Small sizes get fewer, heavier shapes.
func draw(_ px: Int) -> CGImage {
  let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let s = Double(px) / 1024, small = px <= 64
  c.scaleBy(x: s, y: s)
  func path(_ p: [(Double, Double)]) -> CGPath { let m = CGMutablePath(); m.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) }); m.closeSubpath(); return m }
  func fill(_ p: CGPath, _ k: CGColor) { c.addPath(p); c.setFillColor(k); c.fillPath() }
  func disc(_ x: Double, _ y: Double, _ r: Double, _ k: CGColor) { fill(CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil), k) }

  // The page.
  let page = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
  c.saveGState()
  if !small { c.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 22 * s, color: CGColor(gray: 0, alpha: 0.32)) }
  fill(page, paper)
  c.restoreGState()

  // At 16 and 32 px every edge sits on a pixel: two upright panels, a moon, a hill, a caret.
  if px <= 32 {
    let u = 1024.0 / 16, line = px == 16 ? u : u * 0.75
    func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ k: CGColor) { fill(CGPath(rect: CGRect(x: x * u, y: y * u, width: w * u, height: h * u), transform: nil), k) }
    let nx = px == 16 ? 8.0 : 9.0, nw = 13 - nx, fw = px == 16 ? 4.0 : 5.0   // odd inner width at 16 px, so the caret is centred
    box(3, 4, fw, 8, ink)
    c.saveGState()
    c.clip(to: CGRect(x: 3 * u + line * 0.5, y: 4 * u, width: fw * u - line, height: 8 * u - line * 0.5))
    box(3, 7, 5, 5, night); disc((3 + fw / 2) * u, 9.25 * u, 1.4 * u, lamp); box(3, 4, 5, 3.5, ink)
    c.restoreGState()
    box(nx, 4, nw, 8, ink)
    fill(CGPath(rect: CGRect(x: nx * u + line, y: 4 * u + line, width: nw * u - 2 * line, height: 8 * u - 2 * line), transform: nil), paper)
    box(px == 16 ? 10 : 10.5, 6, 1, 4, red)
    return c.makeImage()!
  }

  // Two panels with a slanted gutter.
  let line = small ? 44.0 : 28.0, low = 236.0, high = 788.0
  let first = path([(204, low), (478, low), (540, high), (204, high)]), next = path([(558, low), (820, low), (820, high), (620, high)])

  // First panel: someone on a hill at night, seen against a big low moon.
  c.saveGState()
  c.addPath(first); c.clip()
  fill(first, night)
  disc(372, 584, 130, lamp)
  let hill = CGMutablePath()
  hill.move(to: CGPoint(x: 190, y: 220)); hill.addLine(to: CGPoint(x: 190, y: 400))
  hill.addQuadCurve(to: CGPoint(x: 570, y: 330), control: CGPoint(x: 390, y: 520)); hill.addLine(to: CGPoint(x: 570, y: 220)); hill.closeSubpath()
  fill(hill, ink)
  if !small {
    // A long coat blown to one side, legs apart, hat.
    fill(path([(352, 420), (362, 500), (374, 500), (382, 420)]), ink); fill(path([(394, 420), (388, 500), (402, 500), (420, 420)]), ink)
    fill(path([(362, 604), (404, 604), (414, 560), (420, 486), (384, 494), (318, 470), (350, 540)]), ink)
    disc(383, 624, 21, ink)
    fill(path([(350, 634), (418, 626), (418, 635), (402, 637), (400, 662), (368, 665), (366, 641), (350, 643)]), ink)
  }
  c.restoreGState()
  c.setStrokeColor(ink); c.setLineWidth(line); c.setLineJoin(.miter)
  c.addPath(first); c.strokePath()

  // Next panel: nothing but the caret.
  c.addPath(next); c.strokePath()
  let w = small ? 56.0 : 34.0, h = 236.0
  fill(CGPath(rect: CGRect(x: 704 - w / 2, y: 512 - h / 2, width: w, height: h), transform: nil), red)
  return c.makeImage()!
}

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
  let rep = NSBitmapImageRep(cgImage: draw(points * scale))
  rep.size = NSSize(width: points, height: points)
  try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
