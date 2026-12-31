import AVFoundation
import ATCore

/// Listens to the microphone, and turns what it caught into the two things the app needs: a small file to play and plain samples to read.
/// While it records, sound goes into a .caf file, which can still be read if the app is closed in the middle.
@MainActor final class Recorder: NSObject, AVAudioRecorderDelegate {
  private var tape: AVAudioRecorder?
  /// Called when the system ends a recording by itself: the time is up, or the microphone went away.
  var onEnd: (() -> Void)?
  static let longest: TimeInterval = 600

  /// Asks once; after that the system remembers.
  static func allowed() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }
  static var hasMicrophone: Bool { AVCaptureDevice.default(for: .audio) != nil }

  func start(_ url: URL) throws {
    let form: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 24_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
    let t = try AVAudioRecorder(url: url, settings: form)
    t.isMeteringEnabled = true; t.delegate = self
    guard t.record(forDuration: Self.longest) else { throw ATError("The microphone could not be started. Check that no other app has taken it over.") }
    tape = t
  }
  /// How loud it is right now, 0 to 1.
  var level: Double { guard let t = tape else { return 0 }; t.updateMeters(); return max(0, min(1, (Double(t.averagePower(forChannel: 0)) + 50) / 42)) }
  func stop() { let t = tape; tape = nil; t?.delegate = nil; t?.stop() }
  nonisolated func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully ok: Bool) { Task { @MainActor in if self.tape != nil { self.onEnd?() } } }

  // MARK: Files

  nonisolated static func seconds(_ url: URL) -> Double { (try? AVAudioFile(forReading: url)).map { Double($0.length) / $0.processingFormat.sampleRate } ?? 0 }

  /// Writes the small copy to play. It appears under its own name only once it is whole.
  nonisolated static func pack(_ from: URL, to: URL) throws {
    let room = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: to, create: true)      // outside the library, so sync never sees half a file
    defer { try? FileManager.default.removeItem(at: room) }
    let part = room.appendingPathComponent(to.lastPathComponent)
    try autoreleasepool {
      let i = try AVAudioFile(forReading: from), f = i.processingFormat
      let o = try AVAudioFile(forWriting: part, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: f.sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000], commonFormat: f.commonFormat, interleaved: f.isInterleaved)
      guard let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 65_536) else { throw ATError("The recording could not be read.") }
      while i.framePosition < i.length { try i.read(into: b); if b.frameLength == 0 { break }; try o.write(from: b) }
    }
    _ = try FileManager.default.replaceItemAt(to, withItemAt: part)
  }
  /// The whole recording as 16 kHz mono floats.
  nonisolated static func samples(_ url: URL) throws -> Data {
    let i = try AVAudioFile(forReading: url), f = i.processingFormat
    guard let form = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false), let c = AVAudioConverter(from: f, to: form),
          let a = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 32_768), let b = AVAudioPCMBuffer(pcmFormat: form, frameCapacity: 32_768) else { throw ATError("The recording could not be read.") }
    var out = Data(), broken: Error?
    while true {
      var wrong: NSError?
      let s = c.convert(to: b, error: &wrong) { _, status in
        if i.framePosition >= i.length { status.pointee = .endOfStream; return nil }
        do { try i.read(into: a) } catch { broken = error; status.pointee = .endOfStream; return nil }
        status.pointee = a.frameLength == 0 ? .endOfStream : .haveData
        return a.frameLength == 0 ? nil : a
      }
      if let e = wrong ?? broken { throw e }
      if b.frameLength > 0, let p = b.floatChannelData { out.append(UnsafeBufferPointer(start: p[0], count: Int(b.frameLength))) }
      if s == .endOfStream || s == .error || (s == .inputRanDry && b.frameLength == 0) { break }
    }
    return out
  }
}
