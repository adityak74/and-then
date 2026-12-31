import ATCore
import ATStudio
import AVFoundation
import Foundation
import Testing
@testable import AndThen

/// Voice notes from the recording on. The microphone itself is never opened here.
@MainActor @Suite(.serialized) struct VoiceTests {
  let home: URL, m: AppModel
  init() throws {
    home = FileManager.default.temporaryDirectory.appendingPathComponent("and-then-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    setenv("ANDTHEN_HOME", home.path, 0)
    try #require(Prefs.isTest)
    m = AppModel(library: home.appendingPathComponent("Library", isDirectory: true)); m.prefs.step = .done; m.prefs.chosenPaper = true; m.prefs.autoDraw = false; m.prefs.readAlong = false; m.prefs.tagVoices = true; m.screen = .drawer
    m.hearWords = { d, _, _ in "Mara never got the letter. \(d.count / 64_000)s" }
    m.fileVoice = { _, _, _, _ in ["plot", "mara"] }
  }
  private func done() { m.leave(); m.prefs.store.dictionaryRepresentation().keys.forEach(m.prefs.store.removeObject); try? FileManager.default.removeItem(at: home) }
  private func type(_ s: String, at: Int? = nil) { m.editor.view.setSelectedRange(NSRange(location: at ?? m.editor.length, length: 0)); m.editor.view.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
  private func eventually(_ f: () throws -> Bool) async rethrows -> Bool { for _ in 0..<200 { if try f() { return true }; try? await Task.sleep(nanoseconds: 25_000_000) }; return try f() }
  /// A tape as the recorder leaves it: two seconds of a tone.
  private func tape(_ id: String, _ piece: String, seconds: Double = 2) throws {
    let f = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: false)), n = AVAudioFrameCount(24_000 * seconds)
    let u = m.store.voiceFolder(of: piece).appendingPathComponent("\(id).caf"), o = try AVAudioFile(forWriting: u, settings: f.settings, commonFormat: .pcmFormatInt16, interleaved: false), b = try #require(AVAudioPCMBuffer(pcmFormat: f, frameCapacity: n))
    b.frameLength = n; for i in 0..<Int(n) { b.int16ChannelData![0][i] = Int16(9000 * sin(Double(i) / 9)) }
    try o.write(from: b)
  }
  private func file(_ piece: String, _ name: String) -> Int? { (try? FileManager.default.attributesOfItem(atPath: m.store.voiceFolder(of: piece).appendingPathComponent(name).path))?[.size] as? Int }

  @Test func aRecordingBecomesASortedNoteWithASmallFileToPlay() async throws {
    defer { done() }
    let id = try m.store.create(title: "One", kind: .story, text: "She waited.\n\nThe piano was locked.").id; m.open(id)
    try tape("v1", id); m.stick(VoiceNote(id: "v1", quote: "The piano was locked.", at: 13, seconds: 2), in: id); m.hear("v1", in: id)
    #expect(await eventually { m.voices.first?.tags != nil })
    #expect(m.voices.first?.text == "Mara never got the letter. 2s" && m.voices.first?.tags == ["plot", "mara"] && m.voiceTags == ["mara", "plot"])
    #expect(file(id, "v1.caf") == nil && file(id, "v1.m4a")! > 2000 && abs(Recorder.seconds(m.store.voiceFolder(of: id).appendingPathComponent("v1.m4a")) - 2) < 0.2)
    #expect(try m.store.voices(of: id) == m.voices)
    #expect(try m.store.text(of: id) == "She waited.\n\nThe piano was locked.")          // the draft is never touched
  }
  @Test func itStaysBesideItsLine() async throws {
    defer { done() }
    let id = try m.store.create(title: "One", kind: .story, text: "She waited.\n\nThe piano was locked.\n\nHe left.").id; m.open(id)
    m.stick(VoiceNote(id: "v1", quote: "The piano was locked.", at: 13, text: "x", tags: []), in: id)
    type("Long before that. ", at: 0); #expect(m.voiceAt["v1"] == 31)
    // The words themselves are rewritten: it keeps its place, and learns the new words.
    m.editor.apply("A drawer stood open.", over: m.find("The piano was locked.")[0], name: "Edit"); #expect(m.voiceAt["v1"] == 31)
    m.saveVoices(); #expect(m.voices[0].quote == "A drawer stood open.")
    m.leave(); m.open(id); #expect(m.voiceAt["v1"] == 31)
    // The paragraph is moved to the end.
    m.editor.apply("", over: NSRange(location: 31, length: 22), name: "Cut"); type("\n\nA drawer stood open."); m.followVoices()
    #expect(m.voiceAt["v1"] == m.find("A drawer stood open.")[0].location)
  }
  @Test func aRecordingCutShortIsFoundAgain() async throws {
    defer { done() }
    let id = try m.store.create(title: "One", kind: .story, text: "She waited.").id
    try tape("lost", id); try tape("blip", id, seconds: 0.2); m.open(id)
    #expect(m.voices.map(\.id) == ["lost"] && m.voices[0].quote == "She waited.")
    #expect(await eventually { m.voices.first?.text != nil })
    #expect(file(id, "blip.caf") == nil && file(id, "lost.m4a") != nil)
  }
  @Test func wordsThatArriveAfterThePieceWasPutAwayAreKept() async throws {
    defer { done() }
    m.hearWords = { _, _, _ in try await Task.sleep(nanoseconds: 300_000_000); return "Late." }
    let id = try m.store.create(title: "One", kind: .story, text: "She waited.").id; m.open(id)
    try tape("v1", id); m.stick(VoiceNote(id: "v1", quote: "She waited.", seconds: 2), in: id); m.hear("v1", in: id); m.leave()
    #expect(m.voices.isEmpty)
    #expect(try await eventually { try m.store.voices(of: id).first?.tags == ["plot", "mara"] }); #expect(try m.store.voices(of: id).first?.text == "Late.")
  }
  @Test func theWritersOwnTagsWinAndFailuresKeepTheRecording() async throws {
    defer { done() }
    m.fileVoice = { _, _, _, _ in try await Task.sleep(nanoseconds: 200_000_000); return ["theirs"] }
    let id = try m.store.create(title: "One", kind: .story, text: "She waited.").id; m.open(id)
    m.stick(VoiceNote(id: "v1", text: "Words", seconds: 2), in: id); m.sort("v1", in: id, asked: false); m.changeVoice("v1") { $0.tags = ["mine"] }
    #expect(await eventually { m.sorting.isEmpty }); #expect(m.voices[0].tags == ["mine"])
    m.sort("v1", in: id, asked: true); #expect(await eventually { m.sorting.isEmpty }); #expect(m.voices[0].tags == ["theirs"])
    m.hearWords = { _, _, _ in throw ATError("No.") }
    try tape("v2", id); m.stick(VoiceNote(id: "v2", seconds: 2), in: id); m.hear("v2", in: id)
    #expect(await eventually { m.deaf.contains("v2") }); #expect(m.voices[1].text == nil && file(id, "v2.m4a")! > 0)
  }
  @Test func aRemovedNoteTakesItsRecordingAlong() async throws {
    defer { done() }
    let id = try m.store.create(title: "One", kind: .story, text: "She waited.").id; m.open(id)
    try tape("v1", id); m.stick(VoiceNote(id: "v1", quote: "She waited.", seconds: 2), in: id); m.hear("v1", in: id)
    #expect(await eventually { m.voices.first?.tags != nil })
    m.removeVoice("v1"); #expect(m.openVoices.isEmpty && file(id, "v1.m4a")! > 0)
    m.notices.last?.run?(); #expect(m.openVoices.count == 1)
    m.removeVoice("v1"); m.leavingVoices = []; m.leave(); m.open(id)                      // as after quitting before its time was up
    #expect(m.openVoices.isEmpty && file(id, "v1.m4a") == 0 && m.voices[0].text == "")
  }
  @Test func aPageWithOnlyAVoiceNoteIsNotBlank() throws {
    defer { done() }
    m.begin(.story); let id = try #require(m.project?.id)
    m.stick(VoiceNote(id: "v1", text: "An idea", seconds: 2), in: id)
    m.begin(.story); #expect(m.project?.id != id)
  }
  @Test func insertingIsUndoable() throws {
    defer { done() }
    let id = try m.store.create(title: "One", kind: .story, text: "One.\n\nTwo.").id; m.open(id)
    m.stick(VoiceNote(id: "v1", quote: "One.", text: "Said."), in: id); m.insertVoice("v1")
    #expect(m.editor.text == "One.\n\nSaid.\n\nTwo."); m.editor.undo.undo(); #expect(m.editor.text == "One.\n\nTwo.")
  }
  @Test func agentsCanReadAndSortThem() async throws {
    defer { done() }
    let id = try m.store.create(title: "One", kind: .story, text: "One.").id; m.open(id)
    m.stick(VoiceNote(id: "v1", quote: "One.", text: "Said.", seconds: 3), in: id)
    let r = try await m.handle(method: "list_voice_notes", params: [:], agent: "Codex"); #expect((r["voice_notes"] as? [[String: Any]])?.first?["text"] as? String == "Said.")
    _ = try await m.handle(method: "tag_voice_note", params: ["voice_id": "v1", "tags": "Fix Later, #Mara,, fix later"], agent: "Codex"); #expect(m.voices[0].tags == ["fix later", "mara"])
    await #expect(throws: ATError.self) { try await m.handle(method: "tag_voice_note", params: ["voice_id": "nope", "tags": "x"], agent: "Codex") }
  }
  /// The real engine on a real (synthetic) voice. scripts/voice.sh has to have run; the build server always runs it.
  @Test(.enabled(if: Hearing.isAvailable)) func theEngineHearsWordsAndNotSilence() async throws {
    defer { done() }
    let u = home.appendingPathComponent("said.aiff")
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-o", u.path, "Maybe her brother hid the letter in the piano."]; try p.run(); p.waitUntilExit()
    let t = try await Hearing.words(in: Recorder.samples(u), language: "en").lowercased()
    #expect(t.contains("brother") && t.contains("letter") && t.contains("piano"), "\(t)")
    #expect(try await Hearing.words(in: Data(count: 640_000), language: "en") == "")
    await #expect(throws: ATError.self) { try await Hearing.words(in: Data(count: 64_000), language: "xx") }
  }
}
