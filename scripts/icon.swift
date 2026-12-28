// Draws the icon: an inked comic panel, then an empty one holding only a text caret.
// Usage: swift scripts/icon.swift <folder.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: a) }
let amber = (top: color(0xFFC445), bottom: color(0xFF8A1F)), ink = (top: color(0x33406B), bottom: color(0x161B33))
let hill = (top: color(0x141830), bottom: color(0x080A17)), moon = (top: color(0xFFE9A8), bottom: color(0xFFC240))
let paper = (top: color(0xFFFFFF), bottom: color(0xFFF3DF)), caret = (top: color(0xFF7A1A), bottom: color(0xF2551B))

/// The macOS tile: 824 of 1024, with corners that ease into the sides.
let tile: CGPath = {
  let p = CGMutablePath(), half = 412.0, r = 260.0, n = 2.52
  let corner = (0...60).map { i -> (Double, Double) in
    let t = Double(i) / 60 * .pi / 2
    return (half - r + r * pow(cos(t), 2 / n), half - r + r * pow(sin(t), 2 / n))
  }
  for q in 0..<4 {
    for (x, y) in corner {
      let v = [(x, y), (-y, x), (-x, -y), (y, -x)][q], at = CGPoint(x: 512 + v.0, y: 512 + v.1)
      p.isEmpty ? p.move(to: at) : p.addLine(to: at)
    }
  }
  p.closeSubpath()
  return p
}()

func rounded(_ p: [CGPoint], _ r: Double) -> CGPath {
  let m = CGMutablePath()
  m.move(to: CGPoint(x: (p[0].x + p[1].x) / 2, y: (p[0].y + p[1].y) / 2))
  for i in 1...p.count { m.addArc(tangent1End: p[i % p.count], tangent2End: p[(i + 1) % p.count], radius: r) }
  m.closeSubpath()
  return m
}

/// Units are 1024ths of the canvas, y up.
func draw(_ px: Int) -> CGImage {
  let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let s = Double(px) / 1024, tiny = px <= 32
  c.scaleBy(x: s, y: s)

  func shade(_ p: CGPath, _ k: (top: CGColor, bottom: CGColor)) {
    let b = p.boundingBox
    c.saveGState(); c.addPath(p); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [k.top, k.bottom] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: b.maxY), end: CGPoint(x: 0, y: b.minY), options: [])
    c.restoreGState()
  }
  func shadow(_ p: CGPath, drop: Double, blur: Double, _ k: CGColor) {   // shadows are measured in pixels, not units
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -drop * s), blur: blur * s, color: k)
    c.addPath(p); c.setFillColor(color(0)); c.fillPath(); c.restoreGState()
  }
  /// Light from above catching the edge.
  func rim(_ p: CGPath, _ strength: Double, width: Double) {
    let b = p.boundingBox
    c.saveGState(); c.addPath(p); c.clip()
    c.addPath(p); c.setLineWidth(width * 2); c.replacePathWithStrokedPath(); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, strength), color(0xFFFFFF, 0), color(0xFFFFFF, strength * 0.35)] as CFArray, locations: [0, 0.55, 1])!,
                         start: CGPoint(x: b.minX, y: b.maxY), end: CGPoint(x: b.maxX, y: b.minY), options: [])
    c.restoreGState()
  }

  if !tiny { shadow(tile, drop: 10, blur: 22, color(0, 0.3)) }
  shade(tile, amber)
  if !tiny { rim(tile, 0.75, width: 7) }

  // At 16 and 32 px the gutter is upright and every edge sits on a pixel.
  let u = 64.0
  let first, next, bar: CGPath
  if tiny {
    func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> CGPath { CGPath(roundedRect: CGRect(x: x * u, y: y * u, width: w * u, height: h * u), cornerWidth: r * u, cornerHeight: r * u, transform: nil) }
    first = px == 16 ? box(3, 4, 4, 8, 0.8) : box(3, 3.5, 4.5, 9, 0.9)
    next = px == 16 ? box(8, 4, 5, 8, 0.8) : box(8.5, 3.5, 4.5, 9, 0.9)
    bar = px == 16 ? box(10, 6, 1, 4, 0) : box(10, 5.5, 1.5, 5, 0.4)
  } else {
    first = rounded([CGPoint(x: 212, y: 228), CGPoint(x: 212, y: 796), CGPoint(x: 552, y: 796), CGPoint(x: 484, y: 228)], 62)
    next = rounded([CGPoint(x: 540, y: 228), CGPoint(x: 608, y: 796), CGPoint(x: 812, y: 796), CGPoint(x: 812, y: 228)], 62)
    bar = CGPath(roundedRect: CGRect(x: 676, y: 382, width: 44, height: 260), cornerWidth: 22, cornerHeight: 22, transform: nil)
  }

  if !tiny { for p in [first, next] { shadow(p, drop: 16, blur: 40, color(0x8A3200, 0.5)) } }

  // First panel: a moon over a hill. Nothing else.
  shade(first, ink)
  let b = first.boundingBox, r = b.width * (tiny ? 0.29 : 0.27), level = px == 16 ? 9 * u : b.minY + b.height * 0.62
  let disc = CGPath(ellipseIn: CGRect(x: b.midX - r - (tiny ? 0 : 14), y: level - r, width: 2 * r, height: 2 * r), transform: nil)
  let ground = CGMutablePath()
  ground.move(to: CGPoint(x: b.minX, y: b.minY)); ground.addLine(to: CGPoint(x: b.minX, y: b.minY + b.height * 0.50))
  ground.addCurve(to: CGPoint(x: b.maxX, y: b.minY + b.height * 0.30), control1: CGPoint(x: b.minX + b.width * 0.35, y: b.minY + b.height * 0.56), control2: CGPoint(x: b.minX + b.width * 0.65, y: b.minY + b.height * 0.34))
  ground.addLine(to: CGPoint(x: b.maxX, y: b.minY)); ground.closeSubpath()
  c.saveGState(); c.addPath(first); c.clip()
  if !tiny { shadow(disc, drop: 0, blur: 90, color(0xFFC240, 0.55)) }
  shade(disc, moon)
  shade(ground, hill)
  c.restoreGState()

  // Next panel: nothing but the caret.
  shade(next, paper)
  shade(bar, caret)
  if !tiny { rim(first, 0.5, width: 5); rim(next, 1, width: 5) }
  return c.makeImage()!
}

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
  let rep = NSBitmapImageRep(cgImage: draw(points * scale))
  rep.size = NSSize(width: points, height: points)
  try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
