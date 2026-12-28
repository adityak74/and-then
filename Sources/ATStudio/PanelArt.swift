import AppKit
import ATCore

/// Turns a panel into pictures: vector layers with a light finish of their own per style, or supplied art cropped to fill 3:4.
public enum PanelArt {
  static let units = 900.0            // width of the drawing's own coordinate space
  static let bleed = 60.0             // how far layers run past the canvas, for the reel's camera

  /// Back, mid and front, or one flat image for supplied art. Transparent where empty; height is width * 4 / 3.
  public static func layers(_ panel: Panel, folder: URL, width: Int) throws -> [CGImage] { try render(panel, folder: folder, width: width, bleed: 0) }

  public static func flat(_ panel: Panel, folder: URL, width: Int) throws -> CGImage {
    let all = try layers(panel, folder: folder, width: width)
    guard let c = context(all[0].width, all[0].height) else { throw ATError("The panel could not be drawn: not enough memory.") }
    let r = CGRect(x: 0, y: 0, width: c.width, height: c.height), m = Tint(panel.mood).ground
    c.setFillColor(red: m.r, green: m.g, blue: m.b, alpha: 1); c.fill(r)
    all.forEach { c.draw($0, in: r) }
    return c.makeImage()!
  }
  /// Throws a plain sentence when an SVG fragment holds anything but plain shapes.
  public static func validate(fragment: String) throws { try SVGCheck.check(fragment) }

  /// With `bleed`, SVG layers show that many units more on every side and come out proportionally larger.
  static func render(_ panel: Panel, folder: URL, width: Int, bleed: Double) throws -> [CGImage] {
    guard (8...8192).contains(width) else { throw ATError("A panel can be drawn between 8 and 8192 pixels wide.") }
    if let name = panel.imageFile { return [try supplied(name, folder: folder, width: width)] }
    let scale = Double(width) / units, w = Int((Double(width) + 2 * bleed * scale).rounded()), h = Int((Double(width) * 4 / 3 + 2 * bleed * scale).rounded())
    let box = "\(-bleed) \(-bleed) \(units + 2 * bleed) \(1200 + 2 * bleed)"
    let parts = [panel.back, panel.mid, panel.front]
    try parts.forEach(SVGCheck.check)         // files may have come from another machine or agent
    let art = try parts.map { svg -> CGContext in
      guard let c = context(w, h) else { throw ATError("The panel could not be drawn: not enough memory.") }
      guard svg.contains("<") else { return c }
      guard let image = NSImage(data: SVGCheck.wrap(svg, viewBox: box, width: w, height: h)) else { throw ATError("The panel could not be drawn. Draw it again.") }
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
      image.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
      NSGraphicsContext.restoreGraphicsState()
      return c
    }
    return try Finish.apply(panel.style, to: art, scale: scale, inks: Finish.inks(parts)).map {
      guard let i = $0.makeImage() else { throw ATError("The panel could not be drawn: not enough memory.") }
      return i
    }
  }

  private static func supplied(_ name: String, folder: URL, width: Int) throws -> CGImage {
    let file = folder.appendingPathComponent(name).resolvingSymlinksInPath(), home = folder.resolvingSymlinksInPath()
    guard !name.isEmpty, !name.contains("/"), !name.hasPrefix("."), file.deletingLastPathComponent().path == home.path else {
      throw ATError("The picture must be a file inside this piece's panels folder.")
    }
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                       kCGImageSourceThumbnailMaxPixelSize: 4096] as CFDictionary) else {
      throw ATError("The picture \(name) is missing or cannot be read. Use a PNG, JPEG or HEIC file.")
    }
    let h = Int((Double(width) * 4 / 3).rounded())
    guard let c = context(width, h) else { throw ATError("The panel could not be drawn: not enough memory.") }
    let s = max(Double(width) / Double(image.width), Double(h) / Double(image.height)), iw = Double(image.width) * s, ih = Double(image.height) * s
    c.interpolationQuality = .high
    c.draw(image, in: CGRect(x: (Double(width) - iw) / 2, y: (Double(h) - ih) / 2, width: iw, height: ih))
    return c.makeImage()!
  }

  static let space = CGColorSpace(name: CGColorSpace.sRGB)!
  static func context(_ w: Int, _ h: Int) -> CGContext? {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  }
  /// The light of a drawing whose own mood colour was unusable.
  static func averageColour(_ panel: Panel) -> String? {
    guard let i = try? flat(panel, folder: URL(fileURLWithPath: "/"), width: 60) else { return nil }
    let c = average([i])
    return String(format: "#%02X%02X%02X", Int(c.r * 255), Int(c.g * 255), Int(c.b * 255))
  }
  static func average(_ layers: [CGImage]) -> Tint.RGB {
    guard let c = context(24, 32), let p = c.data?.assumingMemoryBound(to: UInt8.self) else { return (0.5, 0.5, 0.5) }
    c.interpolationQuality = .medium
    layers.forEach { c.draw($0, in: CGRect(x: 0, y: 0, width: 24, height: 32)) }
    var sum = [0.0, 0.0, 0.0]
    for y in 0..<32 { for x in 0..<24 { for i in 0..<3 { sum[i] += Double(p[y * c.bytesPerRow + x * 4 + i]) } } }
    return (sum[0] / 195_840, sum[1] / 195_840, sum[2] / 195_840)
  }
}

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
