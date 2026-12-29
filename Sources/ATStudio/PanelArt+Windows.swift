#if os(Windows)
import ATCore
import Foundation

/// On Windows the app draws a panel's shapes itself; only the rules and the colour are needed here.
public enum PanelArt {
  /// Throws a plain sentence when an SVG fragment holds anything but plain shapes.
  public static func validate(fragment: String) throws { try SVGCheck.check(fragment) }
  /// The light of a drawing whose own mood colour was unusable: the mean of the colours it is painted with.
  static func averageColour(_ panel: Panel) -> String? {
    let re = try! NSRegularExpression(pattern: "#([0-9A-Fa-f]{6})"), all = panel.back.isEmpty ? panel.mid + panel.front : panel.back, n = all as NSString
    let c = re.matches(in: all, range: NSRange(location: 0, length: n.length)).compactMap { Int(n.substring(with: $0.range(at: 1)), radix: 16) }
    guard !c.isEmpty else { return nil }
    func mean(_ shift: Int) -> Int { c.reduce(0) { $0 + ($1 >> shift & 255) } / c.count }
    return String(format: "#%02X%02X%02X", mean(16), mean(8), mean(0))
  }
}
#endif
