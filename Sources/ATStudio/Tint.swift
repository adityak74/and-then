import ATCore
import Foundation

/// Ground and ink from a mood colour. Lightness is fixed per role, so any mood reads: always above 10:1.
struct Tint {
  typealias RGB = (r: Double, g: Double, b: Double)
  var ground: RGB, ink: RGB
  init(_ mood: String, bright wanted: Bool? = nil) {
    let v = Int(Drawing.mood(mood)?.dropFirst() ?? "8A93A0", radix: 16) ?? 0x8A93A0
    let c: RGB = (Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255)
    let bright = wanted ?? (Self.luminance(c) > 0.42)        // a bright scene stands on light paper, a dark one on dark
    let dark = Self.at(0.011, c), light = Self.at(0.80, c)
    ground = bright ? light : dark; ink = bright ? dark : light
  }
  static func luminance(_ c: RGB) -> Double {
    func l(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    return 0.2126 * l(c.r) + 0.7152 * l(c.g) + 0.0722 * l(c.b)
  }
  /// The colour's hue at a given luminance: mixed towards black or white until it fits.
  private static func at(_ target: Double, _ c: RGB) -> RGB {
    let up = luminance(c) < target
    var lo = 0.0, hi = 1.0
    func mix(_ t: Double) -> RGB { up ? (c.r + (1 - c.r) * t, c.g + (1 - c.g) * t, c.b + (1 - c.b) * t) : (c.r * (1 - t), c.g * (1 - t), c.b * (1 - t)) }
    for _ in 0..<24 { let m = (lo + hi) / 2; if (luminance(mix(m)) < target) == up { lo = m } else { hi = m } }
    return mix(hi)
  }
}
