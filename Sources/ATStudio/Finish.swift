#if os(macOS)
import CoreGraphics
import Foundation
import ATCore

/// What the hand and the paper add to each style. Works on raw pixels so it needs no shader compiler.
enum Finish {
  static func apply(_ style: PanelStyle, to art: [CGContext], scale: Double, inks: [[Float]]?) -> [CGContext] {
    switch style {
    case .saturdayCartoon: return art                                        // cel paint is clean
    case .midnightInk:
      return art.map { wobble($0, scale, amount: 2.4, size: 0.4); return $0 }.map { grain($0, scale) { t, _, _ in 1 + (t.white - 0.5) * 0.10 }; return $0 }
    case .gouache:
      return art.map { wobble($0, scale, amount: 6, size: 0.36); grain($0, scale) { t, _, _ in 1 + (t.streak - 0.5) * 0.06 + (t.lump - 0.5) * 0.09 + (t.white - 0.5) * 0.09 }; return $0 }
    case .paperTheatre:
      art.forEach { grain($0, scale) { t, _, _ in 1 + (t.streak - 0.5) * 0.09 + (t.white - 0.5) * 0.06 } }
      return art.enumerated().map { $0.offset == 0 ? $0.element : shadow($0.element, scale, depth: $0.offset == 1 ? 14 : 24) }
    case .storyboard:
      art.forEach { wobble($0, scale, amount: 3, size: 0.3); pencil($0, scale) }
      return art
    case .twoInk:
      guard let inks else { art.forEach { grain($0, scale) { t, _, _ in 1 + (t.white - 0.5) * 0.08 } }; return art }
      art.forEach { print($0, scale, inks) }
      return art
    }
  }

  // MARK: Noise tiles, made once
  private static let side = 512
  struct Texel { var white, lump, streak: Float }
  private static let tile: [Texel] = {
    let n = side, m = n - 1
    var seed: UInt64 = 0x9E3779B97F4A7C15
    func random() -> Float { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Float(seed >> 40) / Float(1 << 24) }
    let white = (0..<n * n).map { _ in random() }
    var lump = [Float](repeating: 0, count: n * n), streak = lump
    for (cell, weight) in [(64, 0.5), (32, 0.3), (16, 0.2)] as [(Int, Float)] {
      let k = n / cell, knots = (0..<k * k).map { _ in random() }
      for y in 0..<n { for x in 0..<n {
        let fx = Float(x % cell) / Float(cell), fy = Float(y % cell) / Float(cell), sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy)
        let i = x / cell, j = y / cell, i1 = (i + 1) % k, j1 = (j + 1) % k
        let a = knots[j * k + i] * (1 - sx) + knots[j * k + i1] * sx, b = knots[j1 * k + i] * (1 - sx) + knots[j1 * k + i1] * sx
        lump[y * n + x] += weight * (a * (1 - sy) + b * sy)
      } }
    }
    for y in 0..<n {                                                         // long soft fibres: a running mean along the row
      var sum: Float = 0
      for x in -24..<24 { sum += white[y * n + (x & m)] }
      for x in 0..<n { streak[y * n + x] = min(1, max(0, 0.5 + (sum / 48 - 0.5) * 4)); sum += white[y * n + ((x + 24) & m)] - white[y * n + ((x - 24) & m)] }
    }
    return (0..<n * n).map { Texel(white: white[$0], lump: min(1, max(0, 0.5 + (lump[$0] - 0.5) * 1.8)), streak: streak[$0]) }
  }()

  private static func rows(_ c: CGContext, _ body: @escaping (_ y: Int, _ row: UnsafeMutablePointer<UInt8>, _ noise: UnsafePointer<Texel>) -> Void) {
    guard let data = c.data?.assumingMemoryBound(to: UInt8.self) else { return }
    let stride = c.bytesPerRow
    tile.withUnsafeBufferPointer { t in
      let base = t.baseAddress!
      DispatchQueue.concurrentPerform(iterations: c.height) { y in body(y, data + y * stride, base) }
    }
  }

  /// Brightness follows paper and brush.
  private static func grain(_ c: CGContext, _ scale: Double, _ f: @escaping (Texel, Int, Int) -> Float) {
    let w = c.width, step = Float(1 / scale)
    rows(c) { y, p, noise in
      let ty = (Int(Float(y) * step) & 511) * 512
      for x in 0..<w where p[x * 4 + 3] != 0 {
        let k = f(noise[ty + (Int(Float(x) * step) & 511)], x, y), a = Float(p[x * 4 + 3])
        for i in 0..<3 { p[x * 4 + i] = UInt8(min(a, max(0, Float(p[x * 4 + i]) * k))) }
      }
    }
  }

  /// Edges wander a little, as a hand does.
  private static func wobble(_ c: CGContext, _ scale: Double, amount: Double, size: Double) {
    guard let data = c.data else { return }
    let w = c.width, h = c.height, stride = c.bytesPerRow, copy = UnsafeMutablePointer<UInt8>.allocate(capacity: stride * h)
    defer { copy.deallocate() }
    memcpy(copy, data, stride * h)
    let step = Float(size / scale), amp = Float(amount * 2 * scale), fw = Float(w - 2), fh = Float(h - 2)
    rows(c) { y, p, noise in
      let ty = Int(Float(y) * step)
      for x in 0..<w {
        let tx = Int(Float(x) * step)
        let sx = min(fw, max(0, Float(x) + (noise[(ty & 511) * 512 + (tx & 511)].lump - 0.5) * amp))
        let sy = min(fh, max(0, Float(y) + (noise[((ty + 217) & 511) * 512 + ((tx + 131) & 511)].lump - 0.5) * amp))
        let ix = Int(sx), iy = Int(sy), fx = sx - Float(ix), fy = sy - Float(iy), q = copy + iy * stride + ix * 4
        for i in 0..<4 {
          let a = Float(q[i]) * (1 - fx) + Float(q[i + 4]) * fx, b = Float(q[i + stride]) * (1 - fx) + Float(q[i + stride + 4]) * fx
          p[x * 4 + i] = UInt8(a * (1 - fy) + b * fy + 0.5)
        }
      }
    }
  }

  /// Graphite catches on the tooth of the paper, so dark lines break up and bare paper stays quiet.
  private static func pencil(_ c: CGContext, _ scale: Double) {
    let w = c.width, step = Float(1.3 / scale)
    rows(c) { y, p, noise in
      let ty = (Int(Float(y) * step) & 511) * 512
      for x in 0..<w where p[x * 4 + 3] != 0 {
        let t = noise[ty + (Int(Float(x) * step) & 511)], a = Float(p[x * 4 + 3])
        let tooth = 0.12 + 0.5 * max(0, t.white - 0.35)
        for i in 0..<3 {
          let paper = a * (i == 2 ? 0.918 : i == 1 ? 0.945 : 0.957), v = Float(p[x * 4 + i])
          p[x * 4 + i] = UInt8(min(a, max(0, (v + max(0, paper - v) * tooth) * (0.985 + t.white * 0.02))))
        }
      }
    }
  }

  private static func shadow(_ c: CGContext, _ scale: Double, depth: Double) -> CGContext {
    guard let i = c.makeImage(), let out = PanelArt.context(c.width, c.height) else { return c }
    out.setShadow(offset: CGSize(width: depth * 0.5 * scale, height: -depth * 0.8 * scale), blur: depth * 1.1 * scale, color: CGColor(srgbRed: 0.05, green: 0.02, blue: 0.10, alpha: 0.55))
    out.draw(i, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
    return out
  }

  // MARK: Two inks
  /// Paper, ink one, ink two, as declared at the start of the back layer, or guessed from the colours used most.
  static func inks(_ parts: [String]) -> [[Float]]? {
    func hexes(_ s: String) -> [String] {
      let re = try! NSRegularExpression(pattern: "#[0-9a-fA-F]{6}\\b"), n = s as NSString
      return re.matches(in: s, range: NSRange(location: 0, length: n.length)).map { n.substring(with: $0.range).lowercased() }
    }
    func rgb(_ h: String) -> [Float] { let v = Int(h.dropFirst(), radix: 16) ?? 0; return [v >> 16 & 255, v >> 8 & 255, v & 255].map { Float($0) / 255 } }
    func light(_ c: [Float]) -> Float { 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2] }
    if let a = parts[0].range(of: "id=\"back-inks\""), let b = parts[0].range(of: "</linearGradient>", range: a.upperBound..<parts[0].endIndex) {
      let c = hexes(String(parts[0][a.upperBound..<b.lowerBound])).map(rgb)
      if c.count == 3, light(c[0]) > light(c[1]), light(c[0]) > light(c[2]), c[1] != c[2] { return c }
    }
    var count: [String: Int] = [:]
    parts.flatMap(hexes).forEach { count[$0, default: 0] += 1 }
    guard count.count >= 3, let paper = count.keys.max(by: { light(rgb($0)) < light(rgb($1)) }) else { return nil }
    let rest = count.filter { $0.key != paper && light(rgb($0.key)) > 0.12 }.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.prefix(2).map { rgb($0.key) }
    return rest.count == 2 ? [rgb(paper)] + rest : nil
  }

  /// Splits the picture into two ink densities, prints tints as dots at two angles, and lets the second ink sit slightly off.
  private static func print(_ c: CGContext, _ scale: Double, _ inks: [[Float]]) {
    guard let data = c.data else { return }
    let w = c.width, h = c.height, stride = c.bytesPerRow, copy = UnsafeMutablePointer<UInt8>.allocate(capacity: stride * h)
    defer { copy.deallocate() }
    memcpy(copy, data, stride * h)
    func ink(_ i: Int) -> (Float, Float, Float) { let v = (0..<3).map { -log(max(0.02, min(1, inks[i][$0] / max(0.05, inks[0][$0])))) }; return (v[0], v[1], v[2]) }
    let A = ink(1), B = ink(2), P = (inks[0][0], inks[0][1], inks[0][2])
    let aa = A.0 * A.0 + A.1 * A.1 + A.2 * A.2, bb = B.0 * B.0 + B.1 * B.1 + B.2 * B.2, ab = A.0 * B.0 + A.1 * B.1 + A.2 * B.2, det = aa * bb - ab * ab
    guard abs(det) > 1e-4 else { return }
    let cell = Float(max(8.5 * scale, 1)), dots = cell >= 3.5, soft = 1.1 / cell, off = max(1, Int((2.5 * scale).rounded())), step = Float(1 / scale)
    let ln = (0..<256).map { -log(max(0.02, Float($0) / 255)) }
    func wave(_ t: Float) -> Float { let f = t - t.rounded(.down); return 4 * abs(f - 0.5) - 1 }      // cheap cosine
    let (ca, sa, cb, sb) = (cos(Float.pi / 12) / cell, sin(Float.pi / 12) / cell, cos(Float.pi * 5 / 12) / cell, sin(Float.pi * 5 / 12) / cell)
    ln.withUnsafeBufferPointer { l in
      rows(c) { y, p, noise in
        let ty = (Int(Float(y) * step) & 511) * 512, fy = Float(y)
        func density(_ q: UnsafePointer<UInt8>) -> (Float, Float) {
          let a = Int(q[3]), up = { (v: UInt8) -> Int in a == 255 ? Int(v) : min(255, Int(v) * 255 / a) }
          let r = max(0, l[up(q[0])] + log1(P.0)), g = max(0, l[up(q[1])] + log1(P.1)), b = max(0, l[up(q[2])] + log1(P.2))
          let ra = r * A.0 + g * A.1 + b * A.2, rb = r * B.0 + g * B.1 + b * B.2
          var x = (ra * bb - rb * ab) / det, z = (rb * aa - ra * ab) / det
          if x < 0 { x = 0; z = rb / bb } else if z < 0 { z = 0; x = ra / aa }
          return (coverage(x, aa), coverage(z, bb))
        }
        /// Density back to the share of paper covered, which is what a tint is.
        func coverage(_ d: Float, _ strength: Float) -> Float { let s = (strength / 3).squareRoot(); return max(0, min(1, (1 - exp(-d * s)) / (1 - exp(-s)))) }
        func screen(_ d: Float, _ u: Float, _ v: Float) -> Float {
          if d > 0.93 { return 1 }; if d < 0.04 { return 0 }; if !dots { return d }
          let t = 0.5 + 0.25 * (wave(u) + wave(v))
          return max(0, min(1, (d - t) / (2 * soft) + 0.5))
        }
        for x in 0..<w where p[x * 4 + 3] != 0 {
          let q = copy + y * stride + x * 4, fx = Float(x)
          let bx = min(w - 1, x + off), by = min(h - 1, y + off / 2), o = copy + by * stride + bx * 4
          let da = density(q).0, db = density(o[3] > 128 ? o : q).1, t = noise[ty + (Int(fx * step) & 511)]
          let patch = 1 - 0.10 * t.white - 0.10 * max(0, t.lump - 0.55)                                 // ink never lies quite evenly
          let ka = screen(da, fx * ca + fy * sa, fy * ca - fx * sa) * patch, kb = screen(db, fx * cb + fy * sb, fy * cb - fx * sb) * patch
          let alpha = Float(q[3])
          p[x * 4] = UInt8(max(0, min(alpha, alpha * P.0 * exp(-ka * A.0 - kb * B.0))))
          p[x * 4 + 1] = UInt8(max(0, min(alpha, alpha * P.1 * exp(-ka * A.1 - kb * B.1))))
          p[x * 4 + 2] = UInt8(max(0, min(alpha, alpha * P.2 * exp(-ka * A.2 - kb * B.2))))
        }
      }
    }
  }
  private static func log1(_ v: Float) -> Float { log(max(0.05, v)) }
}
#endif
