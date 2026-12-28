import AVFoundation

/// A key, a bell and a carriage, made from noise and sine waves. Nothing is recorded or copied.
@MainActor final class Sounds {
  private let engine = AVAudioEngine()
  private var players: [AVAudioPlayerNode] = [], next = 0, ready = false
  private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
  private var keys: [AVAudioPCMBuffer] = [], ring: AVAudioPCMBuffer?, slide: AVAudioPCMBuffer?

  private func prepare() -> Bool {
    if ready { return engine.isRunning || (try? engine.start()) != nil }
    for _ in 0..<6 { let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: format); players.append(p) }
    engine.mainMixerNode.outputVolume = 0.35
    keys = (0..<4).map { k in make(0.07) { t, n in (n * exp(-t * 170) * 0.9 + sin(t * 2 * .pi * (180 + Double(k) * 22)) * exp(-t * 80) * 0.5) * 0.6 } }
    ring = make(1.3) { t, _ in (sin(t * 2 * .pi * 2093) + 0.5 * sin(t * 2 * .pi * 5274) * exp(-t * 5)) * exp(-t * 3.4) * 0.35 }
    slide = make(0.32) { t, n in n * 0.16 * min(1, t * 30) * exp(-t * 5) + (t > 0.26 ? n * exp(-(t - 0.26) * 120) * 0.7 : 0) }
    ready = true
    return (try? engine.start()) != nil
  }
  private func make(_ seconds: Double, _ f: (Double, Double) -> Double) -> AVAudioPCMBuffer {
    let n = AVAudioFrameCount(seconds * 44_100), b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n)!
    b.frameLength = n
    for i in 0..<Int(n) { b.floatChannelData![0][i] = Float(f(Double(i) / 44_100, Double.random(in: -1...1))) }
    return b
  }
  private func play(_ b: AVAudioPCMBuffer?) {
    guard prepare(), let b else { return }
    let p = players[next]; next = (next + 1) % players.count
    p.stop(); p.scheduleBuffer(b); p.play()
  }
  func key() { if prepare() { play(keys.randomElement()) } }
  func bell() { if prepare() { play(ring) } }
  func carriage() { if prepare() { play(slide) } }
}
