import AVFoundation
import Testing
@testable import AndThen

/// Nothing here is played; the sounds are mixed in memory.
@MainActor @Suite struct SoundTests {
  private func wave(_ b: AVAudioPCMBuffer) -> [Float] { Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength))) }
  @Test func eachSoundIsShortLeavesRoomAndEndsInSilence() {
    for (b, longest) in Sounds.keys.map({ ($0, 0.1) }) + [(Sounds.ring, 1.5), (Sounds.slide, 0.5)] {
      let w = wave(b), peak = w.map(abs).max()!
      #expect(Double(w.count) / 44_100 <= longest)
      #expect(peak > 0.1 && peak < 1 && abs(w.last!) < 0.001 && w.allSatisfy(\.isFinite))
    }
  }
  @Test func fastTypingWithTheBellDoesNotClip() {
    var mix = [Float](repeating: 0, count: 44_100 * 2)
    func add(_ b: AVAudioPCMBuffer, at s: Double) { for (i, v) in wave(b).enumerated() where Int(s * 44_100) + i < mix.count { mix[Int(s * 44_100) + i] += v * Sounds.volume } }
    add(Sounds.ring, at: 0.3); add(Sounds.slide, at: 0.3)
    for k in 0..<60 { add(Sounds.keys[k % 4], at: Double(k) * 0.025) }   // forty keys a second
    #expect(mix.map(abs).max()! < 0.9)
  }
}
