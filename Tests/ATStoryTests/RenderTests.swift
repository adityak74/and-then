#if os(macOS)
import AppKit
import ATCore
import SwiftUI
import Testing
@testable import ATStory

/// Pictures of the panel for judging by eye: ANDTHEN_STORY_SHOTS=<folder>. Also run without it, to see that every state can be drawn.
@Suite struct RenderTests {
  @MainActor static func draw(_ v: some View, _ size: CGSize, dark: Bool, contrast: Bool = false) throws -> NSBitmapImageRep {
    let host = NSHostingView(rootView: v.environment(\._colorSchemeContrast, contrast ? .increased : .standard).frame(width: size.width, height: size.height).background(Color(nsColor: .windowBackgroundColor)))
    host.frame = CGRect(origin: .zero, size: size)
    let w = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
    w.appearance = NSAppearance(named: contrast ? (dark ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua) : dark ? .darkAqua : .aqua)
    w.contentView = host
    host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.2)); host.layoutSubtreeIfNeeded()
    let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    rep.size = size
    host.cacheDisplay(in: host.bounds, to: rep)
    return rep
  }

  /// Everything that seldom shows: words gone from the page, things put aside, a question to join two, an adopted idea, an agent's guess, trouble.
  @MainActor static func changing() async throws -> StoryModel {
    let m = try await Made.model(Drafts.station, Answers.station) { m in
      let mira = m.elements.first { $0.name == "Mira Sen" }!.id, leela = m.elements.first { $0.name == "Leela" }!.id, mother = m.elements.firstIndex { $0.name == "Aditya's mother" }!
      m.elements[mother].call = .dismissed
      m.elements.append(StoryElement(id: "guard", kind: .person, name: "The guard", line: "Walks the rails at night", entries: [StoryEntry(standing: .established, text: "He walks the rails.", quote: "The guard walked the rails")]))
      let i = m.elements.firstIndex { $0.id == mira }!
      m.elements[i].entries += [StoryEntry(standing: .possible, text: "She has met Aditya before, as a child.", call: .confirmed), StoryEntry(standing: .established, text: "She carries a lantern.", quote: "She lifted the lantern"),
                                StoryEntry(standing: .inferred, text: "She may be ill.", author: "Codex"), StoryEntry(standing: .inferred, text: "She hates tea.", call: .confirmed, author: "you"),
                                StoryEntry(id: "idea-1", standing: .possible, text: "The letters she speaks of may never have come.", quote: "She writes to me every June")]
      m.links.append(StoryLink(id: "same-1", from: mira, to: leela, entry: StoryEntry(id: "same-1", standing: .inferred, text: "She knows what only Leela could know.", quote: "She was not taken, Adi")))
    }
    return m
  }

  @Test @MainActor func states() async throws {
    let out = ProcessInfo.processInfo.environment["ANDTHEN_STORY_SHOTS"].map { URL(fileURLWithPath: $0) }
    func save(_ name: String, _ m: StoryModel, height: CGFloat, width: CGFloat = 360, dark: Bool = false, contrast: Bool = false, panel: (StoryPanel) -> Void = { _ in }) throws {
      let p = StoryPanel(); panel(p)
      let rep = try Self.draw(StoryView(model: m, panel: p, show: { _ in }), CGSize(width: width, height: height), dark: dark, contrast: contrast)
      let png = try #require(rep.representation(using: .png, properties: [:]))
      #expect(png.count > 8000)
      if let out { try png.write(to: out.appendingPathComponent("\(name).png")) }
    }
    let m = try await Made.model(Drafts.station, Answers.station) { m in for n in ["Aditya", "Leela"] { let i = m.elements.firstIndex { $0.name == n }!; m.elements[i].call = .confirmed } }
    for dark in [false, true] { try save("overview-\(dark ? "dark" : "light")", m, height: 2300, dark: dark) }
    let mira = try #require(m.memory.elements.first { $0.name == "Mira Sen" })
    m.selection = mira.id
    for dark in [false, true] { try save("mira-\(dark ? "dark" : "light")", m, height: 1700, dark: dark) { $0.quotes = Set(mira.entries.prefix(2).map(\.id)) } }
    try save("mira-contrast", m, height: 1100, width: 300, contrast: true)
    m.selection = nil
    try save("states", try await Self.changing(), height: 1500) { $0.aside = true; $0.gone = true }
    let e = try Made.idleModel(Drafts.station)
    try save("empty", e, height: 300)
    e.notice = .init(text: "Unknown woman, new here")
    let line = try Self.draw(StoryNotice(model: e) {}, CGSize(width: 320, height: 40), dark: false)
    if let out { try line.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("notice.png")) }
    let c = try await Self.changing(); c.selection = c.memory.elements.first { $0.name == "Mira Sen" }!.id
    try save("seldom", c, height: 2100) { $0.ideas = [c.selection!]; $0.quotes = Set(c.memory.allEntries.filter { $0.text.contains("lantern") }.map(\.id)) }
    try save("article", try await Made.model(Drafts.article, Answers.article), height: 1500, dark: true)
    try save("hindi", try await Made.model(Drafts.hindi, Answers.hindi), height: 1500)
  }
}
#endif
