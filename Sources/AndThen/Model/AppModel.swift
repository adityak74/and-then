import AppKit
import ATBridge
import ATCore
import ATStore
import ATStory
import ATStudio
import AVFoundation
import Combine
import SwiftUI

struct CardState: Identifiable {
  enum Phase { case loading, result(LensResult), failed(String) }
  var id = UUID()
  var lens: Lens
  var ask: String
  var passage: String
  var range: NSRange
  var phase: Phase = .loading
  var pick = 0
  var arrived: Date?
  var typed = 0
  var by: String?          // the agent who is speaking, when it is not the writer's own assistant
}
struct Notice: Identifiable, Equatable {
  var id = UUID()
  var text: String
  var action: String?
  var run: (() -> Void)?
  var lasting = false
  static func == (a: Notice, b: Notice) -> Bool { a.id == b.id }
}
enum AskFor: Equatable { case question, note }
enum Panelled: Identifiable { case history(Project), styles(Beat), reel, pages, trash
  var id: String { switch self { case .history: return "history"; case .styles: return "styles"; case .reel: return "reel"; case .pages: return "pages"; case .trash: return "trash" } }
}
struct DrawJob: Identifiable { var id = UUID(); var range: NSRange; var text: String; var style: PanelStyle }
struct StyleTry: Identifiable { var id: PanelStyle { style }; var style: PanelStyle; var panel: Panel?; var error: String? }
struct ReelState { var title: String; var chapter: String; var progress = 0.0; var url: URL?; var error: String? }
struct Presence: Equatable { var name: String; var doing: String; var at = Date() }

/// The whole app behind the views. Lives on the main thread; anything slow happens elsewhere and comes back.
@MainActor @Observable final class AppModel {
  enum Screen: Equatable { case firstRun, drawer, writing }
  let prefs: Prefs
  let palette: Palette
  let editor: EditorController
  let strip = StripModel()
  let art = ArtCache()
  let controls = ControlRegistry()
  @ObservationIgnored let store: DiskStore
  @ObservationIgnored let studio: StudioServing
  @ObservationIgnored let hooks = HookRunner()
  @ObservationIgnored let guardian = CrashGuard()
  @ObservationIgnored var server: BridgeServer?
  @ObservationIgnored weak var window: NSWindow?

  var screen: Screen
  var project: Project?
  private(set) var chapters: [Chapter] = []
  private(set) var beats: [Beat] = []
  private(set) var matches: [Int: Panel] = [:]
  private(set) var stale: Set<Int> = []
  private(set) var words = 0
  var panels: [Panel] = []
  var notes: [Note] = []
  var voices: [VoiceNote] = []
  /// Where each voice note stands in the text, kept right while the writer types.
  @ObservationIgnored var voiceAt: [String: Int] = [:]
  var speaking: Speaking?
  var playing: String?
  var played = 0.0
  var openVoice: String?
  /// The one tag the list is narrowed to.
  var voiceTag: String?
  /// Being turned into words; being sorted; those that could not be turned into words.
  @ObservationIgnored var hearing: Set<String> = []
  var sorting: Set<String> = []
  @ObservationIgnored var leavingVoices: Set<String> = []
  var deaf: Set<String> = []
  @ObservationIgnored var hearLast: Task<Void, Never>?
  @ObservationIgnored let recorder = Recorder()
  @ObservationIgnored var player: AVAudioPlayer?
  @ObservationIgnored var hearWords: @Sendable (Data, String, [String]) async throws -> String = { try await Hearing.words(in: $0, language: $1, names: $2) }
  @ObservationIgnored var fileVoice: @Sendable (_ text: String, _ beside: String, _ title: String, _ inUse: [String]) async throws -> [String]
  var pieces: [Piece] = []
  var loadedPieces = false
  var card: CardState?
  var lastCard: CardState?
  var asking: AskFor?
  var openNote: String? { didSet { if openNote != oldValue { marks() } } }
  @ObservationIgnored var firstKeys: [NSEvent] = []
  /// Who Ask Anything goes to; empty means the writer's own assistant.
  var askTo = ""
  var notices: [Notice] = []
  var side = InspectorSide.strip { didSet { prefs.store.set(side.rawValue, forKey: "side") } }
  var story: StoryModel?
  var noticed: StoryModel.Notice?
  @ObservationIgnored var storyWatch: AnyCancellable?
  @ObservationIgnored var touched: [NSRange] = []
  @ObservationIgnored var shown = false
  var foot: Whisper?
  /// The line left for next time, shown until the first keystroke.
  var greeting: String?
  /// What the writer is typing into "And then?" on the way out; nil when not asked.
  var leaving: String?
  /// Why the first panel cannot be drawn yet.
  var needs: String?
  var word: WordCard?
  @ObservationIgnored var taughtNow = false
  @ObservationIgnored var askedAt = -1
  var showing: Panelled?
  var jobs: [DrawJob] = []
  var queue: (done: Int, of: Int)?
  var tries: [StyleTry] = []
  var reel: ReelState?
  var pointers: [(id: String, author: String, label: String)] = []
  var presence: Presence?
  var typing = false { didSet { if typing != oldValue { Chrome.recede(typing, in: window) } } }
  var focusMode = false
  var agentView = false
  var saved: Date?
  var syncing = false
  var syncError: String?
  /// A new version being downloaded; one that is ready to take over; whether to open it after quitting.
  @ObservationIgnored var updating = false
  @ObservationIgnored var update: Updater.Ready?
  @ObservationIgnored var reopening = false
  var turning: PageTurn?
  var growFrom: UnitPoint = .center

  @ObservationIgnored var edits = 0
  @ObservationIgnored var savedEdits = 0
  @ObservationIgnored var saveDue = false
  @ObservationIgnored var lastDisk: String?
  /// Words the last save could not put on disk. Written on the save queue, read after waiting for it.
  @ObservationIgnored let stuck = Stuck()
  @ObservationIgnored private var listing = false
  @ObservationIgnored private var listAgain = false
  /// How many pieces wait in the trash.
  var trashedCount = 0
  @ObservationIgnored var lastKey = Date.distantPast
  @ObservationIgnored let saver = DispatchQueue(label: "andthen.save", qos: .userInitiated)
  @ObservationIgnored var timers: [String: Task<Void, Never>] = [:]
  @ObservationIgnored var lensTask: Task<LensResult, Error>?
  @ObservationIgnored var drawTask: Task<Void, Never>?
  @ObservationIgnored var triesTask: Task<Void, Never>?
  @ObservationIgnored var reelTask: Task<Void, Never>?
  @ObservationIgnored var cardHovered = false
  @ObservationIgnored var refused: Set<Int> = []
  @ObservationIgnored let sounds = Sounds()

  init(library: URL = ATPaths.library) {
    prefs = Prefs(); palette = Palette(paper: .office); store = DiskStore(library: library)
    let box = prefs.modelBox
    studio = Studio(settings: { box.get() })
    let filing = Filing(settings: { box.get() })
    fileVoice = { try await filing.tags(for: $0, beside: $1, title: $2, inUse: $3) }
    editor = EditorController(paper: prefs.paper, scale: prefs.textScale, face: prefs.face)
    screen = prefs.chosenPaper && prefs.step != .page ? .drawer : .firstRun
    palette.turn(to: prefs.paper)
    side = InspectorSide(rawValue: prefs.store.string(forKey: "side") ?? "") ?? .strip
    strip.geometry = editor.geometry
    strip.spanOf = { [editor] r in editor.span(r) }
    strip.caption = { [prefs] _ in prefs.paper.voiceNS(16) }
    palette.onTick = { [weak self] in guard let self else { return }; self.editor.paint(self.palette.c) }
    editor.paint(palette.c)
    wire()
  }

  private func wire() {
    editor.onEdit = { [weak self] r, d in self?.edited(r, d) }
    editor.onSelect = { [weak self] in self?.selectionMoved() }
    editor.onScroll = { [weak self] in self?.strip.nudge = 0 }
    editor.onMeasure = { [weak self] in self?.after("place", 0) { self?.strip.place() } }
    editor.onReturn = { [weak self] in guard let self, self.prefs.paper == .typewriter, self.prefs.sounds else { return }; self.sounds.carriage() }
    editor.view.onEscape = { [weak self] in self?.escape() ?? false }
    editor.view.onFiles = { [weak self] u in self?.importFiles(u); return true }
  }

  /// One named timer each; starting it again replaces the last. Zero means the next turn of the run loop, once.
  func after(_ name: String, _ seconds: Double, _ run: @escaping @MainActor () -> Void) {
    if seconds == 0, timers[name] != nil { return }
    timers[name]?.cancel()
    timers[name] = Task { [weak self] in
      if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
      guard !Task.isCancelled else { return }
      self?.timers[name] = nil
      run()
    }
  }

  // MARK: Opening and closing

  func start() {
    takeOver()
    let crashed = guardian.begin()
    let server = BridgeServer(host: self)
    do { try server.start(); self.server = server } catch { say(error.localizedDescription) }
    if screen != .firstRun, let id = prefs.store.string(forKey: "openPiece"), (try? store.projects().contains { $0.id == id }) == true { open(id, caret: prefs.store.object(forKey: "caret.\(id)") as? Int) }
    refreshPieces()
    if crashed {
      let p = project ?? (try? store.projects().first)
      if let p { say("And Then closed unexpectedly. Your draft is safe.", action: "Show History", lasting: true) { [weak self] in self?.showing = .history(p) } }
    }
    after("sync", 4) { [weak self] in self?.sync(asked: false) }
    watchForUpdates()
  }
  func stop() {
    finishVoice(); saveVoices(); flush(); rememberPlace(); endStory()
    lensTask?.cancel(); drawTask?.cancel(); triesTask?.cancel(); reelTask?.cancel()
    server?.stop(); guardian.end()
  }
  func rememberPlace() {
    prefs.store.set(screen == .writing ? project?.id : nil, forKey: "openPiece")
    if let p = project { prefs.store.set(editor.view.selectedRange().location, forKey: "caret.\(p.id)") }
  }

  func open(_ id: String, caret: Int? = nil) {
    if project?.id == id, screen == .writing { focusText(); return }
    guard leave() else { return }
    do {
      guard let p = try store.projects().first(where: { $0.id == id }) else { throw ATError("That piece is not in the library any more.") }
      let t = try store.text(of: id)
      panels = try store.panels(of: id); notes = try store.notes(of: id)
      project = p; lastDisk = t; greeting = p.finished ? nil : NextLine.of(notes)
      beats = []; chapters = []; matches = [:]; stale = []; refused = []; words = 0
      let page = paper(of: p)
      if page != prefs.paper { dress(page) }
      if p.paper == nil, p.created >= prefs.papersSince { change(id) { $0.paper = page.rawValue } }
      beginStory(project ?? p)
      editor.load(t, kind: p.kind, caret: caret)
      // A small piece is read at once so nothing jumps; a long one is read in the background.
      if t.utf16.count < 60_000 { let s = AppModel.study(t, p.kind, panels); take(s) } else { study() }
      openVoices(id)
      withAnimation(Motion.room) { screen = .writing }
      editor.paint(palette.c); marks()
      window?.title = p.title
      emit(.projectOpened, ["id": id, "title": p.title])
      after("focus", 0.05) { [weak self] in self?.focusText() }
      rememberPlace()
    } catch { say(plain(error)) }
  }
  func focusText() { if screen == .writing, asking == nil { window?.makeFirstResponder(editor.view) } }
  /// Puts the open piece away. Its words are on disk before anything else happens; if they cannot be, it stays open and this is false.
  @discardableResult func leave() -> Bool {
    guard project != nil else { return true }
    stir(); flush()
    if speaking != nil { finishVoice() }
    guard rescue() else { return false }
    rememberPlace()
    triesTask?.cancel(); tries = []; if reel == nil { showing = nil }
    closeCard(); lensTask?.cancel(); word = nil; leaving = nil; needs = nil; foot = nil; greeting = nil; edits = 0; savedEdits = 0; askedAt = -1; asking = nil; openNote = nil; pointers = []
    for t in ["study", "quiet", "settled", "pause", "longPause", "whisper", "eyes", "eyesEnd", "word"] { timers[t]?.cancel(); timers[t] = nil }
    drawTask?.cancel(); queue = nil; jobs = []
    closeVoices(); endStory(); project = nil
    strip.set([])
    return true
  }
  /// When the open piece cannot be saved in its place (its folder is gone, say), the words become a piece of their own. False when even that fails.
  func rescue() -> Bool {
    guard let words = stuck.words, let p = project else { return true }
    if words.allSatisfy(\.isWhitespace) { stuck.words = nil; return true }
    do {
      let new = try store.create(title: p.title, kind: p.kind, text: words)
      stuck.words = nil; notices.removeAll { $0.text.hasPrefix("Your words are still here") }
      say("“\(new.title)” could not be saved where it was, so your words are now in a new piece with the same name.", lasting: true)
      return true
    } catch { say("Your words are still here, but they could not be saved. \(plain(error))", key: "save", lasting: true); return false }
  }
  func showDrawer() {
    guard screen != .firstRun else { return }
    guard leave() else { return }
    if focusMode { setFocus(false) }
    refreshPieces()
    withAnimation(Motion.room) { screen = .drawer }
    window?.title = "And Then"
    prefs.store.removeObject(forKey: "openPiece")
  }

  func begin(_ kind: WorkKind) {
    flush()
    do {
      // An empty page nobody wrote on is used again instead of leaving a pile of them.
      if let old = try store.projects().first(where: { $0.kind == kind && AppModel.blank($0, in: store) }) {
        let page = prefs.paper.rawValue
        if old.id != project?.id { change(old.id) { $0.created = Date(); $0.modified = Date(); $0.finished = false; $0.ended = nil; $0.paper = page } }
        open(old.id, caret: 0)
      } else { open(try store.create(title: kind.untitled, kind: kind, text: "").id, caret: 0) }
    } catch { say(plain(error)) }
  }
  /// Never named and never written on: no words now or in its history, no notes, nothing said, no drawings.
  nonisolated static func blank(_ p: Project, in store: DiskStore) -> Bool {
    guard WorkKind.allCases.contains(where: { $0.untitled == p.title }), let t = try? store.text(of: p.id), t.allSatisfy(\.isWhitespace) else { return false }
    return (try? store.notes(of: p.id).isEmpty && store.voices(of: p.id).isEmpty && store.panels(of: p.id).isEmpty && store.snapshots(of: p.id).isEmpty) ?? false
  }
  /// A key pressed on the empty library starts the story, and lands in it.
  func beginTyping(_ e: NSEvent) {
    firstKeys.append(e)
    guard firstKeys.count == 1 else { return }
    begin(.story)
    // In place of the timer that only moves the cursor, so no key can overtake those that came before it.
    after("focus", 0.05) { [weak self] in guard let self else { return }; let k = self.firstKeys; self.firstKeys = []; guard self.screen == .writing else { return }; self.focusText(); k.forEach(self.editor.view.keyDown) }
  }
  func rename(_ title: String, _ id: String? = nil) {
    let t = title.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    change(id ?? project?.id) { $0.title = t }
    if id == nil || id == project?.id { window?.title = t }
  }
  /// The end, or not yet. On the page the questions and the pencil marks go, and the empty frame closes.
  func finish(_ id: String, _ on: Bool) {
    withAnimation(Motion.room) {
      change(id) { $0.finished = on; $0.ended = on ? Date() : nil }
      guard project?.id == id, project?.finished == on else { return }
      closeCard(); stopAsking(); leaving = nil; greeting = nil; marks(); restrip()
      if on { editor.view.setSelectedRange(NSRange(location: editor.length, length: 0)) }
    }
    guard on, project?.id == id, screen == .writing else { return }
    editor.center(editor.length)
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: "The end.", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }
  var untitled: Bool { project.map { p in WorkKind.allCases.contains { p.title == $0.untitled } } ?? false }
  /// Changes metadata only, starting from what is on disk so two changes never overwrite each other.
  func change(_ id: String?, _ f: (inout Project) -> Void) {
    guard let id else { return }
    do {
      guard var p = try store.projects().first(where: { $0.id == id }) else { return }
      f(&p); try store.save(p)
      if project?.id == id { project = p; story?.project = p }
      if let i = pieces.firstIndex(where: { $0.id == id }) { pieces[i].project = p }
      if listing { listAgain = true }
    } catch { say(plain(error)) }
  }
  func trash(_ id: String) {
    if project?.id == id { showDrawer(); guard project == nil else { return } }
    let title = pieces.first { $0.id == id }?.project.title ?? (try? store.projects().first { $0.id == id }?.title) ?? "Untitled"
    do {
      try store.trash(id)
      withAnimation(Motion.quick) { pieces.removeAll { $0.id == id } }
      let entry = store.trashed().first { $0.project.id == id }?.entry
      refreshPieces()
      say("“\(title)” is in the trash.", action: entry == nil ? nil : "Put Back") { [weak self] in if let entry { self?.putBack(entry) } }
    } catch { say(plain(error)) }
  }
  func putBack(_ entry: String) {
    do { let p = try store.putBack(entry); refreshPieces(); refreshLater(); notices.removeAll { $0.text == "“\(p.title)” is in the trash." } } catch { say(plain(error)) }
  }
  func confirmTrash() {
    guard let p = project, let w = window else { return }
    let a = NSAlert(); a.messageText = "Move “\(p.title)” to the trash?"; a.informativeText = "You can put it back at any time."
    a.addButton(withTitle: "Move to Trash").hasDestructiveAction = true; a.addButton(withTitle: "Cancel")
    a.beginSheetModal(for: w) { r in if r == .alertFirstButtonReturn { self.trash(p.id) } }
  }

  func refreshPieces() {
    let store = self.store
    let open = project?.id
    if open != nil { flush() }
    // One reading at a time: a slow old one must not bring back what has changed since.
    if listing { listAgain = true; return }
    listing = true
    Task.detached(priority: .userInitiated) {
      let list = ((try? store.projects()) ?? []).filter { $0.id == open || !AppModel.blank($0, in: store) }.map { p -> Piece in
        let t = (try? store.text(of: p.id)) ?? "", l = LastLine.of(t), panels = (try? store.panels(of: p.id)) ?? []
        var reels: [(Int, String)] = [], latest: [Panel] = []
        if !panels.isEmpty {
          let s = Beats.split(t, kind: p.kind), m = Beats.match(beats: s.beats, panels: panels)
          latest = s.beats.compactMap { m[$0.id] }.suffix(3)
          reels = s.chapters.filter { c in s.beats.contains { $0.chapter == c.id && m[$0.id] != nil } }.map { ($0.id, $0.title) }
        }
        return Piece(project: p, next: p.finished ? nil : NextLine.of((try? store.notes(of: p.id)) ?? []), lastLine: l.line, caret: l.end, words: Beats.words(t), panels: latest, panelCount: panels.count, reels: reels)
      }
      let gone = store.trashed().count
      await MainActor.run {
        self.listing = false
        if self.listAgain { self.listAgain = false; self.refreshPieces(); return }
        self.pieces = list; self.loadedPieces = true; self.trashedCount = gone
        if self.screen == .drawer { self.palette.light(list.first { !$0.project.finished }?.panels.last?.mood, over: 1) }
      }
    }
  }

  func importFiles(_ urls: [URL]) {
    var last: String?
    for u in urls {
      let ext = u.pathExtension.lowercased()
      guard Import.kinds.contains(ext) else { say("And Then opens Markdown, plain text and Fountain files. \(u.lastPathComponent) is something else."); continue }
      do { last = try store.create(title: u.deletingPathExtension().lastPathComponent, kind: ext == "fountain" ? .screenplay : .story, text: try Import.read(u)).id } catch { say(plain(error)) }
    }
    if last != nil, !prefs.chosenPaper { prefs.chosenPaper = true; if prefs.step == .page { prefs.step = .done } }
    if let last { open(last) }
  }

  // MARK: Writing

  private func edited(_ r: NSRange, _ delta: Int) {
    edits += 1; lastKey = Date()
    let old = r.length - delta
    func move(_ x: NSRange) -> NSRange { EditorController.shift(x, at: r.location, old: old, new: r.length) ?? NSRange(location: r.location, length: 0) }
    for i in beats.indices where NSMaxRange(beats[i].range) >= r.location { beats[i].range = move(beats[i].range) }
    for i in jobs.indices { jobs[i].range = move(jobs[i].range) }
    for i in touched.indices { touched[i] = move(touched[i]) }
    for (k, at) in voiceAt where at >= r.location { voiceAt[k] = at >= r.location + old ? at + delta : r.location }
    touch(r, delta)
    if card != nil { card!.range = move(card!.range); if card!.arrived != nil, delta > 0 { card!.typed += delta; if card!.typed >= 40, !cardHovered { closeCard() } } }
    if word != nil { word!.range = move(word!.range); word!.typed += max(0, delta); if word!.typed >= 40, !cardHovered { closeWord() } }
    beginningHeard(delta)
    if delta > 0, r.length < 3 { hush(); if prefs.paper == .typewriter, prefs.sounds { typed() } }
    if !saveDue { saveDue = true; after("save", 0.2) { [weak self] in self?.save() } }
    after("study", beats.count > 200 ? 0.8 : 0.35) { [weak self] in self?.study() }
    after("settled", 2) { [weak self] in guard let self, let p = self.project else { return }; self.emit(.textSettled, ["id": p.id, "words": String(self.words)]); self.adoptTitle(); self.settleStory(paused: true) }
    after("quiet", 8) { [weak self] in self?.autoDraw() }
    after("sync", 20) { [weak self] in self?.sync(asked: false) }
  }
  private func typed() {
    sounds.key()
    let cols = Int(editor.geometry.column / editor.spec.cell), at = Int((editor.geometry.caret.minX - editor.geometry.textX) / editor.spec.cell)
    if at == cols - 7 { sounds.bell() }
  }
  /// The controls step back while words are arriving.
  private func hush() {
    if !typing { withAnimation(.easeOut(duration: 0.5)) { typing = true } }
    after("hush", 4) { [weak self] in self?.stir() }
  }
  func stir() { if typing { withAnimation(.easeOut(duration: 0.25)) { typing = false } } }

  func save() {
    saveDue = false; timers["save"]?.cancel(); timers["save"] = nil
    guard let id = project?.id, edits != savedEdits else { return }
    let text = String(editor.text), n = edits, store = self.store, stuck = self.stuck, before = lastDisk, watch = syncing || prefs.sync != .off, p = project!
    lastDisk = text
    saver.async { [weak self] in
      let failure: Error? = { do {
        // A sync brought words from another Mac while the writer was typing here: they get a piece of their own before this is written.
        if watch, let before, let disk = try? store.text(of: id), disk != before, disk != text {
          try store.takeSnapshot(of: id, reason: "From another Mac")
          _ = try store.create(title: p.title + " (from another device)", kind: p.kind, text: disk)
          DispatchQueue.main.async { MainActor.assumeIsolated { self?.saidTwice(1); self?.refreshLater() } }
        }
        try store.saveText(text, for: id); stuck.words = nil; return nil } catch { stuck.words = text; return error } }()
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.wrote(id, n, failure) } }
    }
  }
  private func wrote(_ id: String, _ n: Int, _ failure: Error?) {
    guard project?.id == id else { return }
    if let failure {
      lastDisk = nil                                                // what is on disk is not known until a write succeeds
      say("Your words are still here, but they could not be saved. \(plain(failure)) Trying again.", key: "save", lasting: true)
      after("save", 2) { [weak self] in self?.save() }
    } else { savedEdits = max(savedEdits, n); saved = Date(); notices.removeAll { $0.text.hasPrefix("Your words are still here") } }
  }
  /// Waits until every word is on disk.
  func flush() {
    if project != nil { save() }
    saver.sync {}
  }

  struct Study: Sendable { var chapters: [Chapter]; var beats: [Beat]; var matches: [Int: Panel]; var stale: Set<Int>; var words: Int }
  nonisolated static func study(_ t: String, _ kind: WorkKind, _ panels: [Panel]) -> Study {
    let s = Beats.split(t, kind: kind), m = Beats.match(beats: s.beats, panels: panels)
    return Study(chapters: s.chapters, beats: s.beats, matches: m, stale: Set(s.beats.filter { b in m[b.id].map { Beats.isStale($0, for: b) } ?? false }.map(\.id)), words: Beats.words(t))
  }
  /// Re-reads chapters, beats and which panel belongs to which, away from the main thread.
  func study() {
    guard let p = project else { return }
    let t = String(editor.text), n = edits, ps = panels
    Task.detached(priority: .userInitiated) {
      let s = AppModel.study(t, p.kind, ps)
      await MainActor.run {
        guard self.project?.id == p.id else { return }
        if self.edits == n { self.take(s) } else if self.timers["study"] == nil { self.study() }
      }
    }
  }
  func take(_ s: Study) {
    chapters = s.chapters; beats = s.beats; matches = s.matches; stale = s.stale; words = s.words
    followVoices(); restrip(); shine(); marks()
    story?.textChanged(String(editor.text), chapters: s.chapters, beats: s.beats); settleStory(paused: false)
  }
  private func adoptTitle() {
    guard let p = project, p.title == p.kind.untitled, let h = editor.text.prefix(300).split(separator: "\n").first, h.hasPrefix("# "), h.count > 3 else { return }
    rename(String(h.dropFirst(2)))
  }

  private func selectionMoved() { shine(); if focusMode { stir() } }
  var caretBeat: Beat? {
    let at = editor.view.selectedRange().location
    return beats.last { $0.range.location <= at } ?? beats.first
  }
  /// The room takes its light from the panel of the beat being written, or the nearest one before it.
  func shine() {
    guard screen == .writing || project != nil else { return }
    let at = caretBeat?.id ?? 0
    palette.light((0...max(0, at)).reversed().lazy.compactMap { self.matches[$0]?.mood }.first)
  }

  // MARK: Page

  /// Every piece keeps its own page. A new one begins on the page used last.
  func paper(of p: Project) -> Paper { p.paper.flatMap(Paper.init) ?? (p.created < prefs.papersSince ? prefs.paperBefore : prefs.paper) }
  func choose(_ p: Paper) {
    if let now = project, now.paper != p.rawValue { change(now.id) { $0.paper = p.rawValue } }
    guard p != prefs.paper || !prefs.chosenPaper else { return }
    if screen == .writing, p != prefs.paper { turn { self.dress(p) } } else { dress(p) }
  }
  func dress(_ p: Paper) {
    prefs.paper = p
    palette.turn(to: p)
    redress()
  }
  func redress() {
    editor.topInset = 52 + (prefs.paper.hasRuler ? 24 : 0)
    editor.dress(paper: prefs.paper, scale: prefs.textScale, face: prefs.face)
    editor.paint(palette.c); marks(); strip.remeasure()
  }
  func setFocus(_ on: Bool) { withAnimation(Motion.room) { focusMode = on }; editor.focus(on); if on { closeCard() } }

  /// Turns the sheet over in place: a picture of the old page swings away and the new one swings in.
  private func turn(_ change: @escaping () -> Void) {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let before = Snap.view(editor.scroll) else { change(); return }
    change()
    editor.scroll.layoutSubtreeIfNeeded()
    guard let after = Snap.view(editor.scroll) else { return }
    turning = PageTurn(before: before, after: after)
    self.after("turn", 0.9) { [weak self] in self?.turning = nil }
  }

  // MARK: Talking to the person

  func say(_ text: String, action: String? = nil, key: String? = nil, lasting: Bool = false, _ run: (() -> Void)? = nil) {
    let n = Notice(text: text, action: action, run: run, lasting: lasting)
    withAnimation(Motion.quick) { notices.removeAll { $0.text == text }; notices.append(n); if notices.count > 3 { notices.removeFirst() } }
    if !lasting { Task { try? await Task.sleep(nanoseconds: 8_000_000_000); withAnimation(Motion.quick) { self.notices.removeAll { $0.id == n.id } } } }
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }
  func plain(_ e: Error) -> String { (e as? ATError)?.message ?? e.localizedDescription }
  func emit(_ name: AgentEvent.Name, _ payload: [String: String] = [:]) { let e = AgentEvent(name, payload); server?.emit(e); hooks.fire(e) }

  /// Escape puts away the nearest thing: the question field, the card, a note, then focus mode.
  func escape() -> Bool {
    if asking != nil { stopAsking(); return true }
    if leaving != nil { withAnimation(Motion.quick) { leaving = nil }; focusText(); return true }
    if word != nil { closeWord(); return true }
    if card != nil { closeCard(); return true }
    if speaking != nil { finishVoice(); return true }
    if openVoice != nil { openVoice = nil; return true }
    if openNote != nil { openNote = nil; return true }
    if editor.scroll.isFindBarVisible { return false }
    if focusMode { setFocus(false); return true }
    if prefs.step != .done { skipBeginning(); return true }
    return false
  }
}

final class Stuck: @unchecked Sendable {
  private let lock = NSLock(); private var held: String?
  var words: String? { get { lock.withLock { held } } set { lock.withLock { held = newValue } } }
}
struct PageTurn: Identifiable { let id = UUID(); var before: NSImage, after: NSImage }
