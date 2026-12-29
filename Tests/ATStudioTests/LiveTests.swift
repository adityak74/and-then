#if os(macOS)      // looks at the pictures through AppKit
import AppKit
import AVFoundation
import Foundation
import Testing
import ATCore
@testable import ATStudio

/// Tools for judging real output by eye. Off unless asked for:
/// ANDTHEN_LIVE=<folder with jobs.json> makes model calls with the writer's own plan, at most three at once.
/// ANDTHEN_SHEETS=<folder with panel-*.json> writes contact sheets of panels and of a reel, with no model calls.
@Suite struct LiveTests {
  static let env = ProcessInfo.processInfo.environment
  struct Job: Codable { var name: String, look: LensRequest?, draw: Draw? }
  struct Draw: Codable { var text: String, before: String, title: String, kind: WorkKind, style: PanelStyle, cast: [CastEntry] }
  struct Drawn: Codable { var panel: Panel, cast: [CastEntry] }

  @Test(.enabled(if: env["ANDTHEN_LIVE"] != nil)) func live() async throws {
    let dir = URL(fileURLWithPath: Self.env["ANDTHEN_LIVE"]!), only = Self.env["ANDTHEN_ONLY"]?.split(separator: ",").map(String.init)
    let jobs = try JSONDecoder().decode([Job].self, from: Data(contentsOf: dir.appendingPathComponent("jobs.json"))).filter { only?.contains($0.name) ?? true }
    let provider = ModelSettings.Provider(rawValue: Self.env["ANDTHEN_PROVIDER"] ?? "") ?? .claude
    let studio = Studio { ModelSettings(provider: provider) }
    let status = await studio.status(); print("status:", status)
    @Sendable func run(_ j: Job) async {
      let t = Date(), e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
      do {
        let data: Data
        if let l = j.look { data = try e.encode(try await studio.look(l)) } else {
          let d = j.draw!, beat = Beat(id: 0, chapter: 0, range: NSRange(location: 0, length: d.text.utf16.count), text: d.text)
          let r = try await studio.draw(beat: beat, project: Project(title: d.title, kind: d.kind, cast: d.cast), before: d.before, style: d.style)
          data = try e.encode(Drawn(panel: r.panel, cast: r.cast))
        }
        try data.write(to: dir.appendingPathComponent("\(j.name).json"))
        print("done \(j.name) \(String(format: "%.1f", -t.timeIntervalSinceNow)) s")
      } catch { print("FAILED \(j.name) \(String(format: "%.1f", -t.timeIntervalSinceNow)) s:", error.localizedDescription) }
    }
    await withTaskGroup(of: Void.self) { g in
      for (i, j) in jobs.enumerated() { if i >= 3 { await g.next() }; g.addTask { await run(j) } }
    }
  }

  @Test(.enabled(if: env["ANDTHEN_SHEETS"] != nil)) func sheets() async throws {
    let dir = URL(fileURLWithPath: Self.env["ANDTHEN_SHEETS"]!)
    let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("panel-") && $0.hasSuffix(".json") }.sorted()
    let panels = try files.map { try JSONDecoder().decode(Drawn.self, from: Data(contentsOf: dir.appendingPathComponent($0))).panel }
    var t = Date()
    let art = try panels.map { try PanelArt.flat($0, folder: dir, width: 600) }
    print("panels: \(String(format: "%.2f", -t.timeIntervalSinceNow / Double(max(1, art.count)))) s each at 600 px")
    try Self.sheet(art, columns: 3, cell: CGSize(width: 480, height: 640), to: dir.appendingPathComponent("styles.jpg"))
    let reel = dir.appendingPathComponent("reel.mp4")
    t = Date()
    try await ReelRenderer.render(title: Self.env["ANDTHEN_TITLE"] ?? "The last ferry", chapter: "Chapter one", panels: panels, folder: dir, to: reel) { _ in }
    print("reel: \(panels.count) panels in \(String(format: "%.1f", -t.timeIntervalSinceNow)) s, \(try Data(contentsOf: reel).count / 1_000_000) MB")
    let times = Self.env["ANDTHEN_TIMES"]?.split(separator: ",").compactMap { Double($0) } ?? [1.0] + panels.indices.map { 4.0 + Double($0) * 4 } + [2.0 + Double(panels.count) * 4 + 1.2]
    try Self.sheet(try await Self.frames(reel, times), columns: 4, cell: CGSize(width: 324, height: 576), to: dir.appendingPathComponent("reel.jpg"))
  }

  static func frames(_ url: URL, _ times: [Double]) async throws -> [CGImage] {
    let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
    var out: [CGImage] = []
    for t in times { out.append(try await g.image(at: CMTime(seconds: t, preferredTimescale: 600)).image) }
    return out
  }
  static func sheet(_ images: [CGImage], columns: Int, cell: CGSize, to: URL) throws {
    let rows = (images.count + columns - 1) / columns, gap = 12.0
    let w = Double(columns) * (cell.width + gap) + gap, h = Double(rows) * (cell.height + gap) + gap
    let c = try #require(PanelArt.context(Int(w), Int(h)))
    c.setFillColor(gray: 0.5, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.interpolationQuality = .high
    for (i, im) in images.enumerated() {
      c.draw(im, in: CGRect(x: gap + Double(i % columns) * (cell.width + gap), y: h - Double(i / columns + 1) * (cell.height + gap), width: cell.width, height: cell.height))
    }
    try #require(NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.8])).write(to: to)
  }
}
#endif
