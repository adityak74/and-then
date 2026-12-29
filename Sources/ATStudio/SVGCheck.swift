import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import ATCore

/// Only plain shapes get through: known elements and attributes, references inside the same fragment, sane numbers.
enum SVGCheck {
  static let maxBytes = 80_000, maxElements = 1500, maxDepth = 24
  static let elements: Set<String> = ["g", "defs", "path", "polygon", "polyline", "rect", "circle", "ellipse", "line", "linearGradient", "radialGradient", "stop", "clipPath"]
  static let attributes: Set<String> = ["id", "d", "points", "x", "y", "width", "height", "cx", "cy", "r", "rx", "ry", "x1", "y1", "x2", "y2", "fx", "fy",
    "fill", "fill-opacity", "fill-rule", "clip-rule", "stroke", "stroke-width", "stroke-linecap", "stroke-linejoin", "stroke-miterlimit", "stroke-dasharray",
    "stroke-dashoffset", "stroke-opacity", "opacity", "transform", "offset", "stop-color", "stop-opacity", "gradientUnits", "gradientTransform", "spreadMethod", "clip-path", "clipPathUnits"]
  static let numeric: Set<String> = ["d", "points", "x", "y", "width", "height", "cx", "cy", "r", "rx", "ry", "x1", "y1", "x2", "y2", "fx", "fy", "stroke-width", "stroke-dasharray", "stroke-dashoffset", "transform", "gradientTransform"]

  static func wrap(_ fragment: String, viewBox: String, width: Int, height: Int) -> Data {
    Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"\(viewBox)\" width=\"\(width)\" height=\"\(height)\">\(fragment)</svg>".utf8)
  }
  static func check(_ fragment: String) throws {
    guard fragment.utf8.count <= maxBytes else { throw ATError("The drawing is too large: \(fragment.utf8.count / 1000) KB, and the limit is \(maxBytes / 1000) KB. Use fewer shapes.") }
    let bare = fragment.replacingOccurrences(of: "<!--", with: "")
    if bare.contains("<!") || bare.contains("<?") { throw ATError("The drawing may not contain declarations, CDATA or processing instructions.") }
    let reader = Reader(), parser = XMLParser(data: wrap(fragment, viewBox: "0 0 900 1200", width: 900, height: 1200))
    parser.shouldResolveExternalEntities = false
    parser.delegate = reader
    let ok = parser.parse()
    if let p = reader.problem { throw ATError(p) }
    #if canImport(FoundationXML)
    // Outside macOS the parser says all is well when it gave up half way. Then something is still open, or the fragment closed the drawing around it.
    let said = fragment.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression)
    if reader.open || parser.parserError != nil || said.contains("</svg") { throw ATError("The drawing is not well-formed XML: a tag is not closed, or closed twice.") }
    #endif
    if !ok || reader.roots != 1 { throw ATError("The drawing is not well-formed XML: \(parser.parserError?.localizedDescription ?? "a tag is not closed") near line \(parser.lineNumber).") }
    if let missing = reader.used.subtracting(reader.ids).sorted().first { throw ATError("The drawing refers to #\(missing), which is not defined in the same layer.") }
  }

  private final class Reader: NSObject, XMLParserDelegate {
    var problem: String?, ids = Set<String>(), used = Set<String>(), roots = 0
    private var stack: [String] = [], count = 0
    var open: Bool { !stack.isEmpty }
    private static let local = try! NSRegularExpression(pattern: #"^url\(\s*['"]?#([A-Za-z_][\w.-]*)['"]?\s*\)$"#)
    private static let number = try! NSRegularExpression(pattern: #"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?"#)

    func fail(_ p: XMLParser, _ s: String) { if problem == nil { problem = s }; p.abortParsing() }
    func parser(_ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
      defer { stack.append(name) }
      if stack.isEmpty { roots += 1; if roots > 1 { fail(p, "The drawing must be shapes only, without an <svg> tag.") }; return }
      count += 1
      guard SVGCheck.elements.contains(name) else { return fail(p, "The drawing may not contain <\(name.prefix(40))>. Use only plain shapes, groups, gradients and clip paths.") }
      if count > SVGCheck.maxElements { return fail(p, "The drawing has more than \(SVGCheck.maxElements) elements. Use fewer shapes.") }
      if stack.count > SVGCheck.maxDepth { return fail(p, "The drawing is nested too deeply.") }
      for (k, v) in attributes {
        guard SVGCheck.attributes.contains(k) else { return fail(p, "The drawing may not use the attribute \(k.prefix(40)) on <\(name)>.") }
        if k == "id" { ids.insert(v); continue }
        let low = v.lowercased(), n = v as NSString, all = NSRange(location: 0, length: n.length)
        if low.contains("url") || low.contains(":") || low.contains("\\") || low.contains("/") {
          let t = v.trimmingCharacters(in: .whitespaces) as NSString
          guard ["fill", "stroke", "clip-path"].contains(k), let m = Self.local.firstMatch(in: t as String, range: NSRange(location: 0, length: t.length)) else {
            return fail(p, "The drawing may only refer to its own gradients and clip paths, not to “\(v.prefix(40))”.")
          }
          if stack.contains("clipPath") || name == "clipPath" { return fail(p, "A clip path may not use gradients or other clip paths.") }
          used.insert(t.substring(with: m.range(at: 1)))
        }
        if SVGCheck.numeric.contains(k) {
          let nums = Self.number.matches(in: v, range: all).map { abs(Double(n.substring(with: $0.range)) ?? .infinity) }
          if nums.contains(where: { !($0 <= 20_000) }) { return fail(p, "The drawing has a number that is far outside the canvas in \(k).") }
          if k == "stroke-dasharray", v != "none", nums.reduce(0, +) < 2 { return fail(p, "The dashes in the drawing are too small.") }
          if (k == "transform" || k == "gradientTransform"), low.contains("scale"), nums.contains(where: { $0 > 2000 }) { return fail(p, "The drawing is scaled too far.") }
        }
      }
    }
    func parser(_ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { stack.removeLast() }
    func parser(_ p: XMLParser, foundCharacters s: String) {
      if !s.allSatisfy(\.isWhitespace) { fail(p, "The drawing may not contain text (“\(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))”).") }
    }
  }
}
