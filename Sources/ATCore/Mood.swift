import Foundation

/// The window's colours, lit by the mood of the latest panel. Only hue and colourfulness come from the mood;
/// lightness is fixed per role (in OKLCH), so text stays readable whatever the story's light is.
public struct MoodColors: Sendable {
  public typealias RGB = (r: Double, g: Double, b: Double)
  public let ground: RGB, ink: RGB, faint: RGB, accent: RGB

  public init(mood: String?, dark: Bool) {
    let light = mood.flatMap(Self.parse).map(Self.hueAndChroma)
    let hue = light?.hue ?? 4.36                               // a cool blue-grey
    func role(_ lightness: Double, _ maxChroma: Double, neutral: Double) -> RGB {
      Self.color(lightness, light.map { min($0.chroma / 0.12, 1) * maxChroma } ?? neutral, hue)
    }
    if dark {
      ground = role(0.19, 0.040, neutral: 0.006)
      ink = role(0.93, 0.025, neutral: 0.004)
      faint = role(0.70, 0.035, neutral: 0.010)
      accent = role(0.78, 0.130, neutral: 0.050)
    } else {
      ground = role(0.955, 0.035, neutral: 0.004)
      ink = role(0.25, 0.045, neutral: 0.010)
      faint = role(0.49, 0.045, neutral: 0.012)
      accent = role(0.48, 0.140, neutral: 0.060)
    }
  }

  /// WCAG contrast ratio, 1...21.
  public static func contrast(_ a: RGB, _ b: RGB) -> Double {
    func luminance(_ c: RGB) -> Double { 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b) }
    let x = luminance(a), y = luminance(b)
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
  }

  private static func parse(_ s: String) -> RGB? {
    var hex = s.trimmingCharacters(in: .whitespaces)
    if hex.hasPrefix("#") { hex.removeFirst() }
    if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
    guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
    return (Double(v >> 16 & 255) / 255, Double(v >> 8 & 255) / 255, Double(v & 255) / 255)
  }
  private static func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
  private static func gamma(_ c: Double) -> Double { c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055 }

  // OKLab (Björn Ottosson)
  private static func hueAndChroma(_ c: RGB) -> (hue: Double, chroma: Double) {
    let r = linear(c.r), g = linear(c.g), b = linear(c.b)
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    let x = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    let y = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    return (atan2(y, x), hypot(x, y))
  }
  /// Lowers the chroma until the colour exists in sRGB; lightness and hue stay.
  private static func color(_ lightness: Double, _ chroma: Double, _ hue: Double) -> RGB {
    var c = chroma
    while true {
      let a = c * cos(hue), b = c * sin(hue)
      let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
      let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
      let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
      let rgb = [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                 -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                 -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
      if c <= 0 || rgb.allSatisfy({ $0 >= 0 && $0 <= 1 }) {
        let v = rgb.map { gamma(min(max($0, 0), 1)) }
        return (v[0], v[1], v[2])
      }
      c = max(0, c - 0.004)
    }
  }
}
