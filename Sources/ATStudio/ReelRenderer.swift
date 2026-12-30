#if os(macOS)
import AVFoundation
import AppKit
import CoreImage
import ATCore

/// A silent 1080x1920 film of a chapter: each panel with a slow camera, the writer's words under it, and an empty panel at the end.
public enum ReelRenderer {
  static let width = 1080, height = 1920, artHeight = 1440, fps = 30
  static let titleTime = 2.0, panelTime = 4.0, endTime = 3.6, fade = 0.4

  public static func duration(panels: Int) -> Double { titleTime + Double(panels) * panelTime + endTime }

  public static func render(title: String, chapter: String, panels: [Panel], folder: URL, finished: Bool = false, to: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
    guard !panels.isEmpty else { throw ATError("There are no panels in this chapter yet. Draw at least one, then make the reel.") }
    let work = Task.detached(priority: .userInitiated) { try await film(title, chapter, panels, folder, finished, to, progress) }
    try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
  }

  private static func film(_ title: String, _ chapter: String, _ panels: [Panel], _ folder: URL, _ finished: Bool, _ to: URL, _ progress: @Sendable (Double) -> Void) async throws {
    let fm = FileManager.default
    try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
    let box = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: to, create: true), part = box.appendingPathComponent("reel.mp4")
    defer { try? fm.removeItem(at: box) }                  // an old reel stays until the new one is whole
    let writer = try AVAssetWriter(outputURL: part, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
      AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
      AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoExpectedSourceFrameRateKey: fps, AVVideoMaxKeyFrameIntervalKey: 60]])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height, kCVPixelBufferMetalCompatibilityKey as String: true])
    writer.add(input)
    writer.shouldOptimizeForNetworkUse = true
    guard writer.startWriting() else { throw failed(writer.error) }
    writer.startSession(atSourceTime: .zero)
    let ci = CIContext(options: [.workingColorSpace: PanelArt.space, .cacheIntermediates: false])
    let reel = Reel(title: title, chapter: chapter, panels: panels, folder: folder, finished: finished), total = Int((duration(panels: panels.count) * Double(fps)).rounded())
    do {
      for n in 0..<total {
        try Task.checkCancellation()
        while !input.isReadyForMoreMediaData {
          if writer.status == .failed { throw failed(writer.error) }
          try await Task.sleep(nanoseconds: 1_000_000)
        }
        try autoreleasepool {
          var buffer: CVPixelBuffer?
          guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { throw failed(nil) }
          ci.render(try reel.frame(at: Double(n) / Double(fps)), to: buffer, bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: PanelArt.space)
          guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))) else { throw failed(writer.error) }
        }
        if n % 10 == 0 { progress(Double(n) / Double(total)) }
      }
    } catch { writer.cancelWriting(); throw error }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(total), timescale: CMTimeScale(fps)))
    await writer.finishWriting()
    guard writer.status == .completed else { throw failed(writer.error) }
    if fm.fileExists(atPath: to.path) { _ = try fm.replaceItemAt(to, withItemAt: part) } else { try fm.moveItem(at: part, to: to) }
    progress(1)
  }
  private static func failed(_ e: Error?) -> ATError {
    let full = ((e as NSError?)?.code).map { $0 == AVError.diskFull.rawValue } ?? false
    return ATError(full ? "The disk is full. Free some space, then make the reel again." : "The reel could not be written\(e.map { ": \($0.localizedDescription)" } ?? "."). Try again.")
  }
}

/// Knows what every moment looks like. Coordinates have their origin at the bottom left.
final class Reel {
  private let title: String, chapter: String, panels: [Panel], folder: URL, finished: Bool
  private var scenes: [Int: Scene] = [:]
  private struct Scene { var layers: [CIImage], words: CIImage, ground: CIImage, tint: Tint, flat: Bool }
  private let W = Double(ReelRenderer.width), H = Double(ReelRenderer.height), artH = Double(ReelRenderer.artHeight)
  private var titleWords: CIImage?, lastTint: Tint?
  private func titleCard(_ tint: Tint) -> CIImage {
    if let titleWords { return titleWords }
    let c = chapter.trimmingCharacters(in: .whitespaces)
    let made = Words.image([Words.Part(text: title, size: 104, bold: true)] + (c.isEmpty || c == title ? [] : [Words.Part(text: c, size: 46, bold: false)]), tint: tint)
    titleWords = made
    return made
  }
  init(title: String, chapter: String, panels: [Panel], folder: URL, finished: Bool = false) { self.finished = finished; self.title = title; self.chapter = chapter; self.panels = panels; self.folder = folder }

  func frame(at t: Double) throws -> CIImage {
    let first = ReelRenderer.titleTime, each = ReelRenderer.panelTime, fade = ReelRenderer.fade, n = panels.count
    let end = first + Double(n) * each
    let i = t < first ? 0 : min(n, Int((t - first) / each)), start = i == 0 ? 0 : first + Double(i) * each
    var out = i == n ? ending(t - end) : try scene(i, t - start)
    if i > 0, t - start < fade { out = mix(try scene(i - 1, t - (i == 1 ? 0 : start - each)), out, ease((t - start) / fade)) }
    scenes = scenes.filter { $0.key >= i - 1 }
    return out.cropped(to: CGRect(x: 0, y: 0, width: W, height: H))
  }

  private func scene(_ i: Int, _ t: Double) throws -> CIImage {
    let s = try load(i), isFirst = i == 0, length = ReelRenderer.panelTime + (isFirst ? ReelRenderer.titleTime : 0) + ReelRenderer.fade
    let k = min(1, t / length), p = k + (ease(k) - k) * 0.5
    // Six moves: where the camera starts, where it ends, and how much it closes in.
    let moves: [(x0: Double, y0: Double, x1: Double, y1: Double, z0: Double, z1: Double)] = [
      (0, -0.6, 0, 0.5, 0.0, 1), (-1, 0, 1, 0.1, 0.4, 0.5), (0.3, 1, -0.2, -0.8, 0.5, 0.4), (0.5, 0.2, -0.3, -0.2, 1, 0), (1, 0.2, -1, -0.1, 0.4, 0.6), (-0.6, -0.8, 0.6, 0.6, 0.2, 0.9)]
    let m = moves[i % moves.count], cx = m.x0 + (m.x1 - m.x0) * p, cy = m.y0 + (m.y1 - m.y0) * p, z = m.z0 + (m.z1 - m.z0) * p
    var art = s.ground.cropped(to: CGRect(x: 0, y: H - artH, width: W, height: artH))
    for (d, layer) in s.layers.enumerated() {
      let depth = s.flat ? 1.0 : [0.45, 1.0, 1.9][d]
      let scale = s.flat ? 1.05 + 0.05 * z : 1 + [0.012, 0.028, 0.055][d] * z, reach = s.flat ? 24.0 : 20.0
      let e = layer.extent
      art = layer.transformed(by: CGAffineTransform(translationX: W / 2 - cx * reach * depth, y: H - artH / 2 - cy * reach * depth).scaledBy(x: scale, y: scale).translatedBy(x: -e.midX, y: -e.midY))
        .composited(over: art)
    }
    art = art.cropped(to: CGRect(x: 0, y: H - artH, width: W, height: artH))
    let quoteIn = ease((t - (isFirst ? ReelRenderer.titleTime : 0.15)) / 0.5)
    var out = art.composited(over: s.ground)
    if isFirst, quoteIn < 1 { out = opacity(titleCard(s.tint), min(ease(t / 0.5), 1 - ease((t - ReelRenderer.titleTime + 0.3) / 0.35))).composited(over: out) }
    return opacity(s.words, quoteIn).composited(over: out)
  }

  /// The next panel, still empty, with the caret waiting in it. A finished piece has "The end." there and no caret.
  private func ending(_ t: Double) -> CIImage {
    let tint = lastTint ?? Tint(panels.last!.mood), inset = 72.0
    let frame = CGRect(x: inset, y: H - artH + 24, width: W - 2 * inset, height: artH - 24 - inset)
    var out = endCard(tint, frame)
    if !finished, t.truncatingRemainder(dividingBy: 1.06) < 0.53 {
      out = solid(tint.ink).cropped(to: CGRect(x: Words.rightToLeft(panels.last!.quote) ? frame.maxX - 93 : frame.minX + 84, y: frame.maxY - 84 - 130, width: 9, height: 130)).composited(over: out)
    }
    return out
  }
  private var card: CIImage?
  private func endCard(_ tint: Tint, _ frame: CGRect) -> CIImage {
    if let card { return card }
    let c = PanelArt.context(Int(W), Int(H))!
    c.setStrokeColor(red: tint.ink.r, green: tint.ink.g, blue: tint.ink.b, alpha: 1); c.setLineWidth(7); c.stroke(frame)
    let made = Words.image([Words.Part(text: finished ? "The end." : "And then?", size: 128, bold: false)], tint: tint).composited(over: CIImage(cgImage: c.makeImage()!)).composited(over: solid(tint.ground))
    card = made
    return made
  }

  private func load(_ i: Int) throws -> Scene {
    if let s = scenes[i] { return s }
    let p = panels[i], flat = p.imageFile != nil
    let art = try PanelArt.render(p, folder: folder, width: ReelRenderer.width, bleed: flat ? 0 : PanelArt.bleed)
    let tint = Tint(p.mood, bright: Tint.luminance(PanelArt.average(art)) > 0.30)      // a night scene stands on dark, whatever colour its lamp is
    lastTint = tint
    let s = Scene(layers: art.map { CIImage(cgImage: $0) }, words: Words.image([Words.Part(text: p.quote, size: 100, bold: false)], tint: tint), ground: solid(tint.ground), tint: tint, flat: flat)
    scenes[i] = s
    return s
  }
  private func solid(_ c: Tint.RGB) -> CIImage { CIImage(color: CIColor(red: c.r, green: c.g, blue: c.b, colorSpace: PanelArt.space)!).cropped(to: CGRect(x: 0, y: 0, width: W, height: H)) }
  private func ease(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
  private func opacity(_ i: CIImage, _ a: Double) -> CIImage { a >= 1 ? i : i.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)]) }
  private func mix(_ a: CIImage, _ b: CIImage, _ t: Double) -> CIImage { a.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: b, kCIInputTimeKey: t]) }
}

/// The words under the art: set as large as fits, in any script, right to left where the script runs that way.
enum Words {
  struct Part { var text: String, size: Double, bold: Bool }
  static let box = CGRect(x: 72, y: 84, width: 936, height: 344)     // under the art, clear of what phones lay over the bottom edge

  static func image(_ parts: [Part], tint: Tint) -> CIImage {
    var scale = 1.0, text = set(parts, 1, tint)
    while scale > 0.3, !fits(text) { scale *= 0.94; text = set(parts, scale, tint) }
    let c = PanelArt.context(ReelRenderer.width, ReelRenderer.height)!
    let h = min(box.height, measure(text).height), r = CGRect(x: box.minX, y: box.maxY - h - 2, width: box.width, height: h + 2)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    text.draw(with: r, options: [.usesLineFragmentOrigin, .usesFontLeading])
    NSGraphicsContext.restoreGraphicsState()
    return CIImage(cgImage: c.makeImage()!)
  }
  static func measure(_ t: NSAttributedString) -> CGRect { t.boundingRect(with: CGSize(width: box.width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading]) }
  private static func fits(_ t: NSAttributedString) -> Bool {
    guard measure(t).height <= box.height else { return false }
    // No word may be broken: every word has to fit on a line by itself.
    return !t.string.split(whereSeparator: \.isWhitespace).contains { w in
      !w.contains(where: Quote.unspaced) && NSAttributedString(string: String(w), attributes: t.attributes(at: 0, effectiveRange: nil)).size().width > box.width
    }
  }

  static func rightToLeft(_ s: String) -> Bool {
    for u in s.unicodeScalars {
      switch u.properties.isAlphabetic ? u.value : 0 {
      case 0: continue
      case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF: return true
      default: return false
      }
    }
    return false
  }
  private static func set(_ parts: [Part], _ scale: Double, _ tint: Tint) -> NSAttributedString {
    let out = NSMutableAttributedString(), ink = NSColor(srgbRed: tint.ink.r, green: tint.ink.g, blue: tint.ink.b, alpha: 1)
    for (i, p) in parts.enumerated() {
      let text = p.text.split(whereSeparator: \.isWhitespace).joined(separator: " "), size = p.size * scale, rtl = rightToLeft(text)
      let style = NSMutableParagraphStyle()
      style.baseWritingDirection = rtl ? .rightToLeft : .leftToRight
      style.alignment = rtl ? .right : .left
      style.lineBreakStrategy = [.pushOut, .hangulWordPriority]
      style.paragraphSpacingBefore = i > 0 ? size * 0.5 : 0
      let (f, language) = font(for: text, size: size, bold: p.bold)
      var attributes: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: ink, .paragraphStyle: style]
      if let language { attributes[NSAttributedString.Key(kCTLanguageAttributeName as String)] = language }
      out.append(NSAttributedString(string: (i > 0 ? "\n" : "") + text, attributes: attributes))
    }
    return out
  }

  /// A bookish face for each script, all of them part of macOS. The system fills in for the rest.
  static func font(for text: String, size: Double, bold: Bool) -> (NSFont, String?) {
    var count: [String: Int] = [:]
    for u in text.unicodeScalars where u.properties.isAlphabetic {
      let s: String
      switch u.value {
      case 0x0370...0x052F, 0x1C80...0x1C8F, 0x1F00...0x1FFF, 0x2DE0...0x2DFF, 0xA640...0xA69F: s = "gr"      // Greek and Cyrillic
      case 0x0590...0x05FF: s = "he"
      case 0x0600...0x08FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF: s = "ar"
      case 0x0900...0x097F: s = "hi"
      case 0x0980...0x09FF: s = "bn"
      case 0x0A00...0x0A7F: s = "pa"
      case 0x0A80...0x0AFF: s = "gu"
      case 0x0B80...0x0BFF: s = "ta"
      case 0x0C00...0x0C7F: s = "te"
      case 0x0C80...0x0CFF: s = "kn"
      case 0x0D00...0x0D7F: s = "ml"
      case 0x0E00...0x0E7F: s = "th"
      case 0x3040...0x30FF: s = "ja"
      case 0xAC00...0xD7AF: s = "ko"
      case 0x2E80...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF: s = "zh"
      default: s = "la"
      }
      count[s, default: 0] += 1
    }
    var script = count.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key ?? "la"
    if script == "zh", count["ja"] != nil { script = "ja" }
    let own = NSFont(name: "AndThen-Regular", size: 12) != nil && NSFont(name: "AndThen-Bold", size: 12) != nil      // the app's own typeface, where it is registered
    let faces: [String: (String, String)] = [
      "la": own ? ("AndThen-Regular", "AndThen-Bold") : ("Charter-Roman", "Charter-Bold"), "gr": ("Charter-Roman", "Charter-Bold"), "he": ("NewPeninimMT", "NewPeninimMT-Bold"), "ar": ("GeezaPro", "GeezaPro-Bold"), "hi": ("KohinoorDevanagari-Regular", "KohinoorDevanagari-Semibold"),
      "bn": ("KohinoorBangla-Regular", "KohinoorBangla-Semibold"), "pa": ("MuktaMahee-Regular", "MuktaMahee-Bold"), "gu": ("KohinoorGujarati-Regular", "KohinoorGujarati-Bold"),
      "ta": ("TamilSangamMN", "TamilSangamMN-Bold"), "te": ("KohinoorTelugu-Regular", "KohinoorTelugu-Semibold"), "kn": ("NotoSansKannada-Regular", "NotoSansKannada-Bold"),
      "ml": ("MalayalamSangamMN", "MalayalamSangamMN-Bold"), "th": ("Thonburi", "Thonburi-Bold"), "ja": ("HiraMinProN-W3", "HiraMinProN-W6"), "ko": ("AppleMyungjo", "AppleSDGothicNeo-Bold"), "zh": ("STSongti-SC-Regular", "STSongti-SC-Bold")]
    let name = faces[script].map { bold ? $0.1 : $0.0 } ?? ""
    let f = NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    return (f, script == "la" || script == "gr" ? nil : script == "zh" && text.unicodeScalars.contains(where: { "這個們說來時後對開關門見長風".unicodeScalars.contains($0) }) ? "zh-Hant" : script)
  }
}
#endif
