import AppKit
import SwiftUI

/// A plain sRGB colour that can be mixed, measured and handed to AppKit, SwiftUI or Core Graphics.
struct RGB: Equatable {
  var r, g, b: Double
  init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
  init(_ t: (Double, Double, Double)) { r = t.0; g = t.1; b = t.2 }
  init(hex: UInt32) { r = Double(hex >> 16 & 255) / 255; g = Double(hex >> 8 & 255) / 255; b = Double(hex & 255) / 255 }

  static let white = RGB(1, 1, 1), black = RGB(0, 0, 0)

  var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
  var ns: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
  var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
  func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r + (o.r - r) * t, g + (o.g - g) * t, b + (o.b - b) * t) }

  var luminance: Double {
    func f(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
  }
  func contrast(_ o: RGB) -> Double {
    let a = luminance, b = o.luminance
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }
  /// This colour, pushed towards black or white only as far as it takes to be readable on `ground`.
  func readable(on ground: RGB, _ ratio: Double) -> RGB {
    let goal: RGB = RGB.white.contrast(ground) > RGB.black.contrast(ground) ? .white : .black
    var t = 0.0
    while t < 1 {
      let c = mix(goal, t)
      if c.contrast(ground) >= ratio { return c }
      t += 0.05
    }
    return goal
  }
}

/// Every colour a page and its surroundings are painted with. Interpolated as a whole when the story's light changes.
struct PageColors: Equatable {
  /// The workspace around the page; this is where the story's light falls.
  var room = RGB.white, roomInk = RGB.black, roomFaint = RGB.black, roomAccent = RGB.black
  /// The page itself.
  var page = RGB.white, ink = RGB.black, faint = RGB.black, accent = RGB.black, bright = RGB.black, rule = RGB.black, margin = RGB.black
  /// The one solid object some pages have: a book cover, a platen.
  var body = RGB.black
  var isDark: Bool { RGB.white.contrast(room) > RGB.black.contrast(room) }

  func mix(_ o: PageColors, _ t: Double) -> PageColors {
    if t >= 1 { return o }
    var c = self
    for k in PageColors.keys { c[keyPath: k] = self[keyPath: k].mix(o[keyPath: k], t) }
    return c
  }
  static let keys: [WritableKeyPath<PageColors, RGB>] = [\.room, \.roomInk, \.roomFaint, \.roomAccent, \.page, \.ink, \.faint, \.accent, \.bright, \.rule, \.margin, \.body]
}
