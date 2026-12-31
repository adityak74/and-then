import AppKit
import ATCore
import ATStudio
import AVFoundation
import SwiftUI

/// What is being said right now.
struct Speaking: Equatable { var id: String, piece: String, quote: String, began = Date() }

/// Ideas said out loud while writing. Each becomes a sticky note beside the line it was said at: to play, to read, and to find again by its tags.
/// The recording and the words stay on this Mac; only the words go to the writer's assistant, to be sorted.
extension AppModel {
  var openVoices: [VoiceNote] { voices.filter { $0.status == .open } }
  /// Every tag in the piece, the most used first.
  var voiceTags: [String] {
    let all = openVoices.flatMap { $0.tags ?? [] }, n = Dictionary(all.map { ($0, 1) }, uniquingKeysWith: +)
    return n.keys.sorted { (n[$1]!, $0) < (n[$0]!, $1) }
  }

  /// Every tag in the order it first came up: those that decide a note's colour before the rest.
  var voiceTagOrder: [String] {
    let l = openVoices.sorted { $0.created < $1.created }.compactMap(\.tags)
    var out: [String] = []
    for t in l.compactMap(\.first) + l.flatMap({ $0.dropFirst() }) where !out.contains(t) { out.append(t) }
    return out
  }

  // MARK: Saying it

  func toggleVoice() { if speaking != nil { finishVoice() } else { Task { await beginVoice() } } }
  func beginVoice() async {
    guard screen == .writing, showing == nil, project != nil, speaking == nil else { return }
    stopPlaying()
    guard Recorder.hasMicrophone else { say("No microphone was found."); return }
    guard await Recorder.allowed() else {
      say("And Then may not use the microphone. You can allow it in System Settings.", action: "Open Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!) }
      return
    }
    guard let p = project, screen == .writing, speaking == nil else { return }       // the question may have stood there for a while
    let s = Speaking(id: UUID().uuidString.lowercased(), piece: p.id, quote: passage().map { AppModel.anchor($0.text) } ?? "")
    do {
      recorder.onEnd = { [weak self] in self?.finishVoice() }
      try recorder.start(store.voiceFolder(of: p.id).appendingPathComponent("\(s.id).caf"))
      voiceAt[s.id] = passage()?.range.location ?? 0
      stir(); withAnimation(Motion.quick) { speaking = s }
    } catch { say(plain(error)) }
  }
  /// Puts the note beside the page at once. Its words and tags follow when they are ready.
  func finishVoice() {
    guard let s = speaking else { return }
    recorder.stop()
    let tape = store.voiceFolder(of: s.piece).appendingPathComponent("\(s.id).caf"), long = Recorder.seconds(tape)
    withAnimation(Motion.quick) { speaking = nil }
    guard long >= 0.6 else { voiceAt[s.id] = nil; try? FileManager.default.removeItem(at: tape); say("That was too short to keep."); return }
    stick(VoiceNote(id: s.id, quote: s.quote, at: voiceAt[s.id] ?? 0, seconds: long, created: s.began), in: s.piece)
    hear(s.id, in: s.piece)
  }
  func dropVoice() {
    guard let s = speaking else { return }
    recorder.stop(); voiceAt[s.id] = nil
    try? FileManager.default.removeItem(at: store.voiceFolder(of: s.piece).appendingPathComponent("\(s.id).caf"))
    withAnimation(Motion.quick) { speaking = nil }
  }
  func stick(_ v: VoiceNote, in piece: String) {
    guard project?.id == piece else {
      do { try store.saveVoices(store.voices(of: piece) + [v], for: piece) } catch { say(plain(error)) }
      return
    }
    withAnimation(Motion.card) { voices.append(v) }
    place(voices.last!); saveVoices()
  }

  // MARK: Hearing and sorting it

  /// Packs the recording, turns it into words, then has it sorted. Anything that fails leaves the note and the recording as they are.
  func hear(_ id: String, in piece: String) {
    guard hearing.insert(id).inserted else { return }
    let folder = store.voiceFolder(of: piece), tape = folder.appendingPathComponent("\(id).caf"), kept = folder.appendingPathComponent("\(id).m4a")
    let names = project?.id == piece ? story?.memory.elements.filter { $0.call != .dismissed && ($0.kind == .person || $0.kind == .place) }.map(\.name) ?? [] : []
    let language = prefs.voiceLanguage, words = hearWords, before = hearLast
    let work = Task {
      await before?.value                                            // one at a time: it uses a few hundred megabytes for a moment
      defer { hearing.remove(id) }
      do {
        let samples = try await Task.detached(priority: .userInitiated) { () -> Data in
          let raw = FileManager.default.fileExists(atPath: tape.path)
          let s = try Recorder.samples(raw ? tape : kept)
          if raw { try Recorder.pack(tape, to: kept); try? FileManager.default.removeItem(at: tape) }
          return s
        }.value
        let text = try await words(samples, language, names)
        changeVoice(id, in: piece) { $0.text = text }
        emit(.voiceHeard, ["id": piece, "voice_id": id, "text": text])
        if !text.isEmpty, prefs.tagVoices { sort(id, in: piece, asked: false) }
      } catch { deaf.insert(id); say(plain(error)) }
    }
    hearLast = work
  }
  func sort(_ id: String, in piece: String, asked: Bool) {
    guard let v = (project?.id == piece ? voices : (try? store.voices(of: piece)) ?? []).first(where: { $0.id == id }), let text = v.text, !text.isEmpty, sorting.insert(id).inserted else { return }
    let title = (project?.id == piece ? project?.title : nil) ?? "", tags = project?.id == piece ? voiceTags : [], file = fileVoice
    Task {
      defer { sorting.remove(id) }
      do {
        let new = try await file(text, v.quote, title, tags)
        changeVoice(id, in: piece) { if asked || $0.tags == nil { $0.tags = new } }       // the writer's own tags are never replaced unasked
      } catch { if asked { say(plain(error)) } }                    // without an assistant the note is simply not sorted
    }
  }

  // MARK: Keeping it

  /// Changes one note wherever its piece is now: on the page, or already put away.
  func changeVoice(_ id: String, in piece: String? = nil, _ f: (inout VoiceNote) -> Void) {
    guard let piece = piece ?? project?.id else { return }
    if project?.id == piece {
      guard let i = voices.firstIndex(where: { $0.id == id }) else { return }
      withAnimation(Motion.quick) { f(&voices[i]) }
      if voiceTag.map({ !voiceTags.contains($0) }) == true { voiceTag = nil }
      saveVoices()
    } else {
      do { var l = try store.voices(of: piece); guard let i = l.firstIndex(where: { $0.id == id }) else { return }; f(&l[i]); try store.saveVoices(l, for: piece) } catch { say(plain(error)) }
    }
  }
  /// Where each one stands is brought up to date as well, so it is found again after the words around it have changed.
  func saveVoices() {
    guard let p = project, !voices.isEmpty else { return }
    rehang()
    do { try store.saveVoices(voices, for: p.id) } catch { say(plain(error)) }
    after("sync", 20) { [weak self] in self?.sync(asked: false) }
  }
  private func rehang() {
    for i in voices.indices where voices[i].status == .open {
      guard let at = voiceAt[voices[i].id] else { continue }
      voices[i].at = at
      let s = editor.ns
      guard s.length > 0, find(voices[i].quote).isEmpty || voices[i].quote.isEmpty else { continue }
      let r = s.paragraphRange(for: NSRange(location: min(at, s.length), length: 0)), t = s.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines)
      if !t.isEmpty { voices[i].quote = AppModel.anchor(t) }
    }
  }
  /// Finds its line again: the words it was left beside, or the place they were at.
  func place(_ v: VoiceNote) { voiceAt[v.id] = find(v.quote).min { abs($0.location - v.at) < abs($1.location - v.at) }?.location ?? min(max(0, v.at), editor.length) }
  /// A note goes along when its words were moved, or came back after an undo.
  func followVoices() { for v in openVoices where !v.quote.isEmpty { let at = voiceAt[v.id] ?? v.at, n = (v.quote as NSString).length; if at + n > editor.length || editor.ns.substring(with: NSRange(location: at, length: n)) != v.quote, let r = find(v.quote).min(by: { abs($0.location - at) < abs($1.location - at) }) { voiceAt[v.id] = r.location } } }
  /// Reads the notes of the piece just opened. A recording cut short by a crash is found here and kept.
  func openVoices(_ id: String) {
    voices = (try? store.voices(of: id)) ?? []; voiceAt = [:]; voiceTag = nil; openVoice = nil
    voices.forEach(place)
    // Removed, but the app was closed before its recording could go.
    for v in voices where v.status == .dismissed && !leavingVoices.contains(v.id) && (v.text != "" || hasRecording(v)) { wipeVoice(v.id, in: id) }
    let folder = store.library.appendingPathComponent(id).appendingPathComponent("voice")
    for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "caf" {
      let v = f.deletingPathExtension().lastPathComponent
      guard speaking?.id != v, !hearing.contains(v), !voices.contains(where: { $0.id == v }) else { continue }
      let long = Recorder.seconds(f)
      guard long >= 0.6 else { try? FileManager.default.removeItem(at: f); continue }
      let end = passage().map { AppModel.anchor($0.text) } ?? ""
      stick(VoiceNote(id: v, quote: end, at: editor.view.selectedRange().location, seconds: long), in: id)
    }
    for v in openVoices where v.text == nil && hasRecording(v) { hear(v.id, in: id) }
  }
  func closeVoices() {
    finishVoice(); stopPlaying(); saveVoices()
    voices = []; voiceAt = [:]; openVoice = nil; voiceTag = nil
  }
  private func recording(_ v: VoiceNote) -> URL? {
    guard let p = project else { return nil }
    let f = store.library.appendingPathComponent(p.id).appendingPathComponent("voice")
    return [v.file, "\(v.id).caf"].map(f.appendingPathComponent).first { ((try? FileManager.default.attributesOfItem(atPath: $0.path))?[.size] as? Int ?? 0) > 0 }
  }
  func hasRecording(_ v: VoiceNote) -> Bool { recording(v) != nil }

  /// Takes a note away. The recording itself goes when the chance to put it back has passed. Sync carries files but never deletes
  /// them, so an empty one is left in its place, and that takes the sound off the writer's other devices too.
  func removeVoice(_ id: String) {
    guard let piece = project?.id, voices.contains(where: { $0.id == id }) else { return }
    if playing == id { stopPlaying() }
    openVoice = nil
    changeVoice(id) { $0.status = .dismissed }
    say("The voice note is removed.", action: "Put Back") { [weak self] in self?.changeVoice(id, in: piece) { $0.status = .open } }
    leavingVoices.insert(id)
    Task {
      try? await Task.sleep(nanoseconds: 12_000_000_000)
      leavingVoices.remove(id)
      if (try? store.voices(of: piece))?.first(where: { $0.id == id })?.status == .dismissed { wipeVoice(id, in: piece) }
    }
  }
  func wipeVoice(_ id: String, in piece: String) {
    let f = store.voiceFolder(of: piece), kept = f.appendingPathComponent("\(id).m4a")
    try? FileManager.default.removeItem(at: f.appendingPathComponent("\(id).caf"))
    if FileManager.default.fileExists(atPath: kept.path) { try? Data().write(to: kept, options: .atomic) }
    changeVoice(id, in: piece) { $0.text = ""; $0.quote = ""; $0.tags = [] }
  }
  /// Only ever runs from the writer's own click.
  func insertVoice(_ id: String) {
    guard let v = voices.first(where: { $0.id == id }), let t = v.text, !t.isEmpty else { return }
    let s = editor.ns, at = min(voiceAt[id] ?? v.at, s.length), end = NSMaxRange(s.paragraphRange(for: NSRange(location: at, length: 0)))
    let atBreak = end == 0 || s.character(at: end - 1) == 10
    openVoice = nil
    editor.apply(end == 0 ? t : atBreak ? "\n" + t + "\n" : "\n\n" + t, over: NSRange(location: end, length: 0), name: "Insert")
  }

  // MARK: Playing it

  func play(_ id: String) {
    if playing == id { stopPlaying(); return }
    stopPlaying()
    guard speaking == nil, let v = voices.first(where: { $0.id == id }) else { return }
    guard let u = recording(v), let p = try? AVAudioPlayer(contentsOf: u), p.play() else { say("The recording is not on this Mac yet. It comes with the next sync."); return }
    player = p; playing = id
    after("playing", 0.1) { [weak self] in self?.followPlaying() }
  }
  private func followPlaying() {
    guard let p = player, playing != nil else { return }
    guard p.isPlaying else { stopPlaying(); return }
    played = p.duration > 0 ? p.currentTime / p.duration : 0
    after("playing", 0.1) { [weak self] in self?.followPlaying() }
  }
  func stopPlaying() { timers["playing"]?.cancel(); timers["playing"] = nil; player?.stop(); player = nil; playing = nil; played = 0 }
}
