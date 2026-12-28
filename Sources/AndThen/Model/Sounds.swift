import AVFoundation

/// A key, a bell and a carriage, made from noise and sine waves. Nothing is recorded or copied.
@MainActor final class Sounds {
  static let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
  static let volume: Float = 0.35
  static let keys = (0..<4).map { k in make(0.07) { t, n in (n * exp(-t * 170) * 0.9 + sin(t * 2 * .pi * (180 + Double(k) * 22)) * exp(-t * 80) * 0.5) * 0.6 } }
  static let ring = make(1.3) { t, _ in (sin(t * 2 * .pi * 2093) + 0.5 * sin(t * 2 * .pi * 5274) * exp(-t * 5)) * exp(-t * 3.4) * 0.35 }
  static let slide = make(0.32) { t, n in n * 0.16 * min(1, t * 30) * exp(-t * 5) + (t > 0.26 ? n * exp(-(t - 0.26) * 120) * 0.7 : 0) }

  private let engine = AVAudioEngine()
  /// Keys take turns; the bell and the carriage have their own, so fast typing never cuts them off.
  private var fingers: [AVAudioPlayerNode] = [], own = AVAudioPlayerNode(), next = 0, resting: Task<Void, Never>?

  private func ready() -> Bool {
    if fingers.isEmpty {
      fingers = (0..<6).map { _ in AVAudioPlayerNode() }
      for p in fingers + [own] { engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: Sounds.format) }
      engine.mainMixerNode.outputVolume = Sounds.volume
    }
    // Nothing runs while nobody types.
    resting?.cancel(); resting = Task { [weak self] in try? await Task.sleep(nanoseconds: 10_000_000_000); if !Task.isCancelled { self?.hush() } }
    return engine.isRunning || (try? engine.start()) != nil
  }
  static func make(_ seconds: Double, _ f: (Double, Double) -> Double) -> AVAudioPCMBuffer {
    let n = AVAudioFrameCount(seconds * 44_100), b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n)!
    b.frameLength = n
    // The last hundredth of a second fades, or the end clicks.
    for i in 0..<Int(n) { b.floatChannelData![0][i] = Float(f(Double(i) / 44_100, Double.random(in: -1...1)) * min(1, Double(Int(n) - 1 - i) / 441)) }
    return b
  }
  private func play(_ b: AVAudioPCMBuffer, _ p: () -> AVAudioPlayerNode) {
    guard ready() else { return }
    let p = p(); p.stop(); p.scheduleBuffer(b); p.play()
  }
  func key() { play(Sounds.keys.randomElement()!) { next = (next + 1) % fingers.count; return fingers[next] } }
  func bell() { play(Sounds.ring) { own } }
  func carriage() { play(Sounds.slide) { own } }
  func hush() { resting?.cancel(); resting = nil; if engine.isRunning { engine.stop() } }
}
