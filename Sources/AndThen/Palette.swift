import AppKit
import ATCore
import SwiftUI

/// The colours on screen right now. When the story's light changes they travel there over about two seconds.
@MainActor @Observable final class Palette {
  private(set) var paper: Paper
  private(set) var dark = false
  private(set) var mood: String?
  private(set) var c: PageColors
  @ObservationIgnored private var from: PageColors
  @ObservationIgnored private var to: PageColors
  @ObservationIgnored private var began: CFTimeInterval = 0
  @ObservationIgnored private var length: CFTimeInterval = 2
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored var onTick: (() -> Void)?

  static var strong: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }

  init(paper: Paper, mood: String? = nil, dark: Bool = false) {
    self.paper = paper; self.mood = mood; self.dark = dark
    let now = paper.colors(mood: mood, dark: dark, strong: Palette.strong)
    from = now; to = now; c = now
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.jump() } }
  }

  func turn(to paper: Paper) { guard paper != self.paper else { return }; self.paper = paper; jump() }
  func set(dark: Bool) { guard dark != self.dark else { return }; self.dark = dark; jump() }
  func light(_ mood: String?, over seconds: Double = 2) {
    guard mood != self.mood else { return }
    self.mood = mood
    let goal = paper.colors(mood: mood, dark: dark, strong: Palette.strong)
    guard goal != to else { return }
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { jump(); return }
    from = c; to = goal; began = CACurrentMediaTime(); length = seconds
    if timer == nil {
      let t = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
      RunLoop.main.add(t, forMode: .common); timer = t
    }
  }
  private func jump() { timer?.invalidate(); timer = nil; to = paper.colors(mood: mood, dark: dark, strong: Palette.strong); from = to; c = to; onTick?() }
  private func step() {
    let t = min(1, (CACurrentMediaTime() - began) / length), e = t * t * (3 - 2 * t)
    c = from.mix(to, e)
    if t >= 1 { timer?.invalidate(); timer = nil }
    onTick?()
  }

  /// A steady colour for each voice in the margin, readable on the page.
  func voice(_ author: String, slot: Int) -> RGB {
    if paper == .onebit { return c.ink }
    if author == "you" { return c.accent }
    return Palette.voices[slot % Palette.voices.count].readable(on: c.page, 4.6)
  }
  static let voices: [RGB] = [0xC8501E, 0x1F7A5C, 0x7B3FA8, 0xB3235B, 0x2C62B8, 0x8A6A00, 0x0E7C8C, 0x9A3B2A].map { RGB(hex: $0) }
}
