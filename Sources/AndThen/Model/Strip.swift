import ATCore
import ATStudio
import AppKit
import SwiftUI

/// One place in the strip: a drawn panel, one being drawn, or the empty panel at the end.
struct Slot: Identifiable, Equatable {
  enum Kind: Equatable { case panel(Panel, stale: Bool), drawing, end }
  var id: String
  var kind: Kind
  var beat: Int?
  var range: NSRange
  var words: String                // caption
  var height: CGFloat = 0
  var textY: CGFloat = 0           // centre of the beat, in the document
  var top: CGFloat = 0, bottom: CGFloat = 0
  var stripY: CGFloat = 0          // centre of the slot, in the strip
}

/// Keeps panels standing beside the beats they draw, although the two columns have different heights.
///
/// Both columns are joined at the centre of every beat. Between two joints the strip travels faster than the text, never
/// slower, so a panel with room around it stays exactly level with its beat and crowded panels slide past in time.
@MainActor @Observable final class StripModel {
  private(set) var slots: [Slot] = []
  private(set) var height: CGFloat = 0
  var width: CGFloat = 260 { didSet { if width != oldValue { measure(); place() } } }
  /// What the writer scrolled by hand over the strip once the text could not move any further.
  var nudge: CGFloat = 0
  /// The last frame says "The end.", so with the caret in the last beat it is the one kept in sight.
  var finished = false
  @ObservationIgnored var caption: (String) -> NSFont = { _ in .systemFont(ofSize: 13) }
  @ObservationIgnored var spanOf: (NSRange) -> (top: CGFloat, bottom: CGFloat) = { _ in (0, 0) }
  @ObservationIgnored var geometry: EditorGeometry!
  private var joints: [(text: CGFloat, strip: CGFloat)] = []

  static let gap: CGFloat = 28
  var panelHeight: CGFloat { (width * 4 / 3).rounded() }
  static func lead(_ g: EditorGeometry) -> CGFloat { 124 }

  func set(_ s: [Slot]) { slots = s; measure(); place() }
  func remeasure() { measure(); place() }
  private func measure() {
    for i in slots.indices {
      var h = panelHeight
      if !slots[i].words.isEmpty {
        let r = (slots[i].words as NSString).boundingRect(with: NSSize(width: width - 4, height: 400), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: caption(slots[i].words)])
        h += 12 + min(r.height.rounded(.up), 66)
      }
      slots[i].height = h
    }
  }
  /// Re-reads where the beats are. Called at most once per turn of the run loop.
  func place() {
    guard geometry != nil else { return }
    let lead: CGFloat = StripModel.lead(geometry)
    var t0: CGFloat = 0, p0: CGFloat = 0, need = lead
    joints = [(0, 0)]
    var s = slots
    for i in s.indices {
      var t: CGFloat
      if s[i].kind == .end { t = max(geometry.textEnd, t0 + 1) } else { let b = spanOf(s[i].range); t = (b.top + b.bottom) / 2; s[i].top = b.top; s[i].bottom = b.bottom }
      t = max(t, t0 + 0.5)
      let p = max(p0 + (t - t0), p0 + need + s[i].height / 2)
      s[i].textY = t; s[i].stripY = p
      joints.append((t, p)); t0 = t; p0 = p; need = s[i].height / 2 + StripModel.gap
    }
    if s != slots { slots = s }
    let bottom = max(p0 + (s.last?.height ?? 0) / 2 + 90, p0 + max(0, geometry.height - t0))
    joints.append((max(geometry.height, t0 + 1), bottom)); height = bottom
  }

  func strip(at text: CGFloat) -> CGFloat {
    guard let k = joints.firstIndex(where: { $0.text >= text }), k > 0 else { return joints.last?.strip ?? 0 }
    let a = joints[k - 1], b = joints[k]
    return a.strip + (b.strip - a.strip) * (text - a.text) / max(0.5, b.text - a.text)
  }
  /// How far the strip is scrolled for the current text position.
  var offset: CGFloat {
    let g = geometry!, h = g.view.height, most = max(0, g.height - h), y = min(max(0, g.scrollY), most)
    // The line of sight: the top edge at the very start, the middle of the window for most of the piece, the bottom edge at the end.
    let caret = min(1, max(0, g.caret.midY / max(1, g.textEnd)))
    let f: CGFloat = most >= h ? (y < h / 2 ? y / h : y > most - h / 2 ? 1 - (most - y) / h : 0.5) : { let share = most / h; return caret * (1 - share) + (most > 0 ? y / most : 0) * share }()
    let raw = strip(at: y + h * f) - h * f
    // While the page itself fits the window, the strip moves only as far as its own last panel needs.
    let whole = max(0, height - h), own = min(whole, max(0, (slots.last.map { $0.stripY + $0.height / 2 + 90 } ?? 0) - h))
    return min(max(0, kept(raw, y, h) + nudge), own + (whole - own) * min(1, most / h))
  }
  /// The panel of the beat being written.
  var active: Slot? { let c = geometry.caret.midY; return slots.last { $0.kind != .end && $0.top <= c && c <= $0.bottom + 90 } }
  /// While the caret is in sight, the whole panel of its beat is too. The pull lets go gently as the caret scrolls away.
  private func kept(_ raw: CGFloat, _ y: CGFloat, _ h: CGFloat) -> CGFloat {
    guard var s = active ?? (finished ? slots.last : nil) else { return raw }
    if finished, slots.count > 1, s.id == slots[slots.count - 2].id { s = slots[slots.count - 1] }
    let c = geometry.caret.midY - y, pull = 1 - min(1, max(0, max(-c, c - h)) / 160)
    let want = min(max(raw, s.stripY + s.height / 2 + 20 - h), s.stripY - s.height / 2 - 124)
    return raw + (want - raw) * pull
  }
  func canNudge(_ d: CGFloat) -> Bool { let was = offset; nudge += d; let now = offset; if now == was { nudge -= d }; return now != was }
}

/// Rendered panel layers, made off the main thread and kept while there is room.
@MainActor @Observable final class ArtCache {
  struct Art { var layers: [CGImage]; var bits: CGImage? }
  private var made: [String: Art] = [:]
  private(set) var failed: Set<String> = []
  @ObservationIgnored private var order: [String] = []
  @ObservationIgnored private var busy: Set<String> = []

  func art(_ p: Panel, folder: URL, width: CGFloat, scale: CGFloat, bits: Bool) -> Art? {
    let px = Int((width * max(1, scale) / 40).rounded(.up) * 40), key = "\(p.id)-\(px)-\(bits)"
    if let a = made[key] { return a }
    guard !busy.contains(key), !failed.contains(key) else { return nil }
    busy.insert(key)
    let dots = Int(width)
    Task.detached(priority: .userInitiated) {
      let l = try? PanelArt.layers(p, folder: folder, width: px)
      let b = bits ? (try? PanelArt.flat(p, folder: folder, width: dots)).flatMap(OneBit.dither) : nil
      await MainActor.run {
        self.busy.remove(key)
        guard let l, !l.isEmpty else { self.failed.insert(key); return }
        self.made[key] = Art(layers: l, bits: b); self.order.append(key)
        if self.order.count > 90 { self.made[self.order.removeFirst()] = nil }
      }
    }
    return nil
  }
}

/// Turns a picture into black and white dots, one per point, by passing each dot's error on to its neighbours.
enum OneBit {
  static func dither(_ image: CGImage) -> CGImage? {
    let w = image.width, h = image.height
    guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.interpolationQuality = .high
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let d = c.data?.bindMemory(to: UInt8.self, capacity: w * h) else { return nil }
    var histogram = [Int](repeating: 0, count: 256)
    for i in 0..<w * h { histogram[Int(d[i])] += 1 }
    func level(_ share: Double) -> Double { var n = 0; for i in 0..<256 { n += histogram[i]; if Double(n) >= share * Double(w * h) { return Double(i) } }; return 255 }
    let low = level(0.04), high = max(low + 20, level(0.97))
    var e = [Double](repeating: 0, count: w * h)
    for i in 0..<w * h { e[i] = pow(min(1, max(0, (Double(d[i]) - low) / (high - low))), 0.72) }
    for y in 0..<h {
      for x in 0..<w {
        let i = y * w + x, v = e[i] > 0.5 ? 1.0 : 0, r = (e[i] - v) / 8
        d[i] = v > 0 ? 255 : 0
        for (dx, dy) in [(1, 0), (2, 0), (-1, 1), (0, 1), (1, 1), (0, 2)] where x + dx >= 0 && x + dx < w && y + dy < h { e[(y + dy) * w + x + dx] += r }
      }
    }
    return c.makeImage()
  }
}
