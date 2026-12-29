import ATCore
#if canImport(Combine)
import Combine
#endif
import Foundation

/// The living story of one open piece. The app reports what the writer does; everything else happens by itself, one question to the model at a time.
@MainActor public final class StoryModel: ObservableObject {
  public enum Activity: Equatable, Sendable {
    case idle, reading, thinking                      // thinking: the mentor or possibilities, asked for by the writer
    case catchingUp(done: Double)                     // 0...1
  }
  public struct Notice: Equatable, Identifiable, Sendable { 
    public let id = UUID(), text: String, element: String?
    public init(text: String, element: String? = nil) { self.text = text; self.element = element }
  }

  @Published public private(set) var memory = StoryMemory()
  @Published public private(set) var activity: Activity = .idle
  /// Why reading stopped, in a sentence. Shown quietly in the panel.
  @Published public private(set) var problem: String?
  /// The one line for the foot of the page. Goes away by itself.
  @Published public internal(set) var notice: Notice?
  /// The element open in the panel, nil for the overview.
  @Published public var selection: String?
  /// Words of the draft that have not been read.
  @Published public private(set) var unreadWords = 0
  /// Off: nothing is read unless asked for.
  @Published public var readsAlong = true
  @Published private(set) var places: [String: Int] = [:]        // entry id -> where its quote stands
  @Published private(set) var liveClashes: [StoryClash] = []

  public var project: Project
  public let folder: URL
  private let store: StoryStore, reader: StoryReader
  private var text = "", chapters: [Chapter] = [], beats: [Beat] = []
  private(set) var draft = StoryDraft("", chapters: [], beats: [])
  private var stamp = 0, draftStamp = -1                          // which version of the text `draft` was made from
  private var settled = Set<String>(), lastEdit = Date.distantPast, failures = 0, heldUntil = Date.distantPast
  private var checking: Task<Void, Never>?, waiting: Task<Void, Never>?, working: Task<Void, Never>?, saving: Task<Void, Never>?, clearing: Task<Void, Never>?
  private var last: (@MainActor (StoryModel) async -> Void)?
  private let pace: Double                                        // 1 = real time; tests go faster

  public convenience init(folder: URL, project: Project, settings: @escaping @Sendable () -> ModelSettings) {
    self.init(folder: folder, project: project, reader: StoryReader(settings: settings))
  }
  init(folder: URL, project: Project, reader: StoryReader, pace: Double = 1) {
    self.folder = folder; self.project = project; self.reader = reader; self.pace = pace
    store = StoryStore(folder: folder)
    memory = store.load()
  }
  deinit { [checking, waiting, working, clearing].forEach { $0?.cancel() } }

  // MARK: From the app

  /// Call on every change of the text, and once when the piece opens. Cheap.
  public func textChanged(_ text: String, chapters: [Chapter], beats: [Beat]) {
    guard text != self.text || stamp == 0 else { return }
    self.text = text; self.chapters = chapters; self.beats = beats
    if stamp > 0 { lastEdit = Date() }
    stamp += 1
    checking?.cancel()
    checking = Task { [weak self, pace] in
      if self?.stamp ?? 0 > 1 { try? await Task.sleep(for: .seconds(0.6 * pace)) }
      if !Task.isCancelled { await self?.refresh() }
    }
    if !settled.isEmpty { schedule() }
  }
  /// The writer has paused in, or left, this beat.
  public func settle(beat: Int) {
    guard let b = beats.first(where: { $0.id == beat }) else { return }
    let new = StoryDraft.marks(b.text).filter { memory.read[$0] == nil }
    guard !new.isEmpty else { return }
    settled.formUnion(new); schedule()
  }
  /// Reads everything not read yet, from the start. `stop()` keeps what has been understood so far.
  public func catchUp() { start { await $0.readAll() } }
  /// Repeats what failed last.
  public func tryAgain() { heldUntil = .distantPast; problem = nil; if let last { start(last) } }
  public func stop() { waiting?.cancel(); working?.cancel(); settled.removeAll() }
  /// Sync has changed the files of this piece.
  public func reload() { guard store.isStale else { return }; persist(); Task { await refresh() } }
  /// Before closing or quitting: everything is on disk when this returns.
  public func flush() { saving?.cancel(); persist() }

  // MARK: Keeping up with the page

  /// Brings the index, the marks for quotes that left the page, and the order up to date with the text.
  func refresh() async {
    while draftStamp != stamp {
      let (t, c, b, s) = (text, chapters, beats, stamp)
      let d = await Task.detached(priority: .utility) { StoryDraft(t, chapters: c, beats: b) }.value
      if s > draftStamp { draft = d; draftStamp = s }
      if Task.isCancelled { return }
    }
    let d = draft, m = memory
    let r = await Task.detached(priority: .utility) { (StoryMerge.recheck(m, draft: d), Self.locate(m, d), d.unread(m.read).reduce(0) { $0 + Beats.words($1.text) }) }.value
    if Task.isCancelled { return }
    guard m == memory, d === draft else { return await refresh() }      // something happened meanwhile
    if r.0 != memory { memory = r.0; save() }
    if r.1.places != places { places = r.1.places }
    if r.1.clashes != liveClashes { liveClashes = r.1.clashes }
    if r.2 != unreadWords { unreadWords = r.2 }
  }
  private nonisolated static func locate(_ m: StoryMemory, _ d: StoryDraft) -> (places: [String: Int], clashes: [StoryClash]) {
    var at: [String: Int] = [:]
    for e in m.allEntries where !e.quote.isEmpty {
      if let r = d.find(e.quote, near: d.chapters.indices.contains(e.chapter) ? d.chapters[e.chapter].range : nil) { at[e.id] = r.range.location }
    }
    // Once either place is rewritten, the clash is over.
    return (at, m.clashes.filter { $0.call == .none && d.find($0.first) != nil && d.find($0.second) != nil })
  }

  // MARK: Reading along

  private func schedule() {
    guard readsAlong else { return }
    waiting?.cancel()
    waiting = Task { [weak self, pace] in
      while !Task.isCancelled {
        guard let self, let wait = self.quietTime() else { return }
        if wait <= 0 { break }
        try? await Task.sleep(for: .seconds(max(0.02, wait * pace)))
      }
      if !Task.isCancelled { self?.start { await $0.readSettled() } }
    }
  }
  /// Seconds until the settled text can be read, nil when there is none. A few words, or a sentence still open, get more time.
  private func quietTime() -> Double? {
    let new = beats.flatMap { $0.text.components(separatedBy: .newlines) }.filter { StoryDraft.mark($0).map { settled.contains($0) && memory.read[$0] == nil } ?? false }
    guard !new.isEmpty else { settled.removeAll(); return nil }
    let ended = new.last!.last { !$0.isWhitespace && !"\"'”’»」』)*_".contains($0) }.map { ".!?…。！？।॥؟۔".contains($0) } ?? true
    let patience = ended && new.reduce(0, { $0 + Beats.words($1) }) >= 25 ? 2.0 : 7.0
    return max(patience - Date().timeIntervalSince(lastEdit) / pace, heldUntil.timeIntervalSinceNow / pace)
  }

  /// One piece of work at a time; what is asked for while another runs waits for it.
  private func start(_ work: @escaping @MainActor (StoryModel) async -> Void) {
    let before = working
    last = work
    working = Task { [weak self] in
      if let before { await before.value }
      guard let self, !Task.isCancelled else { return }
      await work(self)
      self.activity = .idle
      if !self.settled.isEmpty, !Task.isCancelled { self.schedule() }
    }
  }
  func idle() async { while let w = working { await w.value; if w == working { return } } }      // for tests

  private func readSettled() async {
    await refresh()
    let all = draft.unread(memory.read)
    // The little that surrounds it is read along, so a short piece never has gaps.
    let few = all.reduce(0) { $0 + $1.text.utf8.count } <= StoryReader.settledSize
    let batch = StoryReader.batch(few ? all : all.filter { !settled.isDisjoint(with: $0.marks) }, size: StoryReader.settledSize)
    guard !batch.isEmpty else { settled.removeAll(); return }
    activity = .reading
    _ = await read(batch, announce: true)
  }
  private func readAll() async {
    problem = nil; failures = 0; heldUntil = .distantPast
    await refresh()
    let total = max(1, draft.unread(memory.read).reduce(0) { $0 + $1.text.utf8.count })
    activity = .catchingUp(done: 0)
    while !Task.isCancelled {
      let left = draft.unread(memory.read)
      let batch = StoryReader.batch(left, size: StoryReader.catchUpSize)
      guard !batch.isEmpty else { return }
      activity = .catchingUp(done: min(0.99, max(0, 1 - Double(left.reduce(0) { $0 + $1.text.utf8.count }) / Double(total))))
      guard await read(batch, announce: false) else { return }
    }
  }
  private func read(_ batch: [StoryDraft.Passage], announce: Bool) async -> Bool {
    do {
      let got = try await reader.read(batch, draft: draft, memory: memory, title: project.title, kind: project.kind)
      try Task.checkCancellation()
      await refresh()                                             // the writer may have gone on; quotes are checked against the page as it is now
      let near = batch.dropFirst().reduce(batch[0].range) { NSUnionRange($0, $1.range) }
      let r = StoryMerge.apply(got.change, refs: got.refs, to: memory, draft: draft, near: near, author: "claude", roomy: near.length > StoryReader.settledSize)
      memory = r.memory
      for p in batch { for m in p.marks { memory.read[m] = String(p.chapter); settled.remove(m) } }
      problem = nil; failures = 0; heldUntil = .distantPast
      save(); await refresh()
      if announce { tell(r.news) }
      return true
    } catch { fail(error); return false }
  }
  private func fail(_ error: Error) {
    if Task.isCancelled || error is CancellationError { return }
    problem = (error as? ATError)?.message ?? "The story could not be read just now. \(error.localizedDescription)"
    failures += 1
    heldUntil = Date().addingTimeInterval(min(3600, 60 * pow(3, Double(failures - 1))) * pace)
  }

  private func tell(_ news: [StoryNews]) {
    guard let n = news.first else { return }
    let more = news.filter { $0.kind == .new }.count
    let line: String
    switch n.kind {
    case .new: line = more > 2 ? "\(n.text) and \(more - 1) more, new here" : more == 2 ? "\(news.filter { $0.kind == .new }.map(\.text).joined(separator: " and ")), new here" : "\(n.text), new here"
    case .answered: line = "Answered: \(n.text)"
    case .same: line = "\(n.text) may be someone you know"
    case .clash: line = "Two places disagree"
    }
    let shown = Notice(text: line, element: n.element)
    notice = shown
    clearing?.cancel()
    clearing = Task { [weak self, pace] in
      try? await Task.sleep(for: .seconds(7 * pace))
      if !Task.isCancelled, self?.notice?.id == shown.id { self?.notice = nil }
    }
  }

  // MARK: The mentor, when asked

  /// What is working, one question, and places that disagree.
  public func askMentor() {
    start { m in
      await m.refresh(); m.activity = .thinking; m.problem = nil
      do {
        let c = try await m.reader.advise(draft: m.draft, memory: m.memory, title: m.project.title, kind: m.project.kind)
        try Task.checkCancellation(); await m.refresh()
        m.set(StoryMerge.advise(c, to: m.memory, draft: m.draft, author: "claude", now: Date()))
      } catch { m.fail(error) }
    }
  }
  /// Three possibilities about an element, or the whole piece. They stay possibilities until the writer adopts one.
  public func askPossibilities(about element: String? = nil) {
    start { m in
      await m.refresh(); m.activity = .thinking; m.problem = nil
      do {
        let c = try await m.reader.imagine(about: m.element(element), draft: m.draft, memory: m.memory, title: m.project.title, kind: m.project.kind)
        try Task.checkCancellation(); await m.refresh()
        m.set(StoryMerge.imagine(c, about: element, to: m.memory, draft: m.draft, author: "claude", now: Date()))
      } catch { m.fail(error) }
    }
  }

  // MARK: The writer decides

  public func keep(_ element: String) { change(element) { $0.call = .confirmed } }
  public func putAside(_ element: String) { change(element) { $0.call = .dismissed }; if selection == element { selection = nil } }
  public func rename(_ element: String, to name: String) {
    guard let name = StoryMerge.clean(name, 200) else { return }
    change(element) { e in
      guard name != e.name else { return }
      if !e.aliases.contains(e.name) { e.aliases.append(e.name) }
      e.aliases.removeAll { $0 == name }
      e.name = name; e.nameIsWriters = true
      if e.call == .none { e.call = .confirmed }
    }
  }
  public func describe(_ element: String, as line: String) {
    let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
    change(element) { e in
      if e.shownLine == line { return }
      if let i = e.entries.firstIndex(where: \.isLine) { e.entries[i].text = line }
      else { e.entries.append(StoryEntry(id: "line-\(e.id)", standing: .inferred, text: line, call: .confirmed, author: StoryEntry.writer)) }
      if e.call == .none { e.call = .confirmed }
    }
  }
  public enum Addition: String, CaseIterable, Sendable { case fact, look, question }
  /// `element` nil: about the whole piece.
  public func add(_ text: String, as what: Addition = .fact, to element: String?) {
    guard let text = StoryMerge.clean(text, 1000) else { return }
    let id = UUID().uuidString.lowercased()
    let e = StoryEntry(id: what == .look ? "look-\(id)" : id, standing: what == .question ? .open : .inferred, text: text, call: what == .question ? .kept : .confirmed, author: StoryEntry.writer)
    if let element { change(element) { $0.entries.append(e); if $0.call == .none { $0.call = .confirmed } } } else { var m = memory; m.threads.append(e); set(m) }
  }
  @discardableResult public func addElement(_ kind: StoryElement.Kind, name: String) -> String? {
    guard let name = StoryMerge.clean(name, 200) else { return nil }
    let e = StoryElement(kind: kind, name: name, nameIsWriters: true, call: .confirmed)
    var m = memory; m.elements.append(e); set(m)
    return e.id
  }
  /// Confirms a guess or adopts a possibility. It stays marked as the writer's decision, not as words on the page.
  public func confirm(_ entry: String) {
    var m = memory
    if let l = m.links.first(where: { $0.entry.id == entry }), l.entry.isSame {
      // The one with a real name takes the other in.
      func named(_ id: String) -> Int { element(id).map { ($0.nameIsWriters ? 2 : 0) + (StoryMerge.isProper($0.name, draft) ? 1 : 0) } ?? 0 }
      return named(l.to) > named(l.from) ? merge(l.from, into: l.to) : merge(l.to, into: l.from)
    }
    if m.edit(entry, { $0.call = .confirmed }) { set(m) }
  }
  public func dismiss(_ entry: String) {
    var m = memory
    if let i = m.clashes.firstIndex(where: { $0.id == entry }) { m.clashes[i].call = .dismissed; return set(m) }
    if m.edit(entry, { $0.call = .dismissed }) { set(m) }
  }
  /// Brings back what was put aside: an entry or an element.
  public func restore(_ id: String) {
    var m = memory
    if let i = m.elements.firstIndex(where: { $0.id == id }) { if m.elements[i].mergedInto == nil { m.elements[i].call = .confirmed } }
    else { m.edit(id) { $0.call = .kept } }
    set(m)
  }
  public func edit(_ entry: String, text: String) {
    guard let text = StoryMerge.clean(text, 1000) else { return }
    var m = memory
    m.edit(entry) { e in
      guard e.text != text else { return }
      e.text = text; e.author = StoryEntry.writer
      if e.standing == .open { e.call = .kept } else { if e.standing == .possible || e.standing == .established { e.standing = .inferred }; e.call = .confirmed }
    }
    set(m)
  }
  /// Everything about `element` moves to `target`, whose name stays.
  public func merge(_ element: String, into target: String) {
    var m = memory
    m.absorb(element, into: target)
    if let i = m.elements.firstIndex(where: { $0.id == target }), m.elements[i].call == .none { m.elements[i].call = .confirmed }
    set(m)
    if selection == element { selection = target }
  }

  /// Looks of people and places, for drawing: only what the page says or the writer confirmed.
  public func castForPanels() -> [CastEntry] {
    memory.elements.filter { $0.call != .dismissed && $0.kind != .idea }.compactMap { e in
      let looks = e.entries.filter { $0.isLook && $0.holds && (e.kind == .person || e.kind == .place || e.isKept) }.map(\.text)
      return looks.isEmpty ? nil : CastEntry(name: e.name, look: looks.joined(separator: " "))
    }
  }

  // MARK: Storage

  func element(_ id: String?) -> StoryElement? { id.flatMap { id in memory.elements.first { $0.id == id } } }
  private func change(_ element: String, _ edit: (inout StoryElement) -> Void) {
    var m = memory
    guard let i = m.elements.firstIndex(where: { $0.id == element }), m.elements[i].mergedInto == nil else { return }
    edit(&m.elements[i]); set(m)
  }
  func set(_ m: StoryMemory) { guard m != memory else { return }; memory = m; save(); Task { await refresh() } }
  private func save() {
    saving?.cancel()
    saving = Task { [weak self] in try? await Task.sleep(for: .milliseconds(300)); if !Task.isCancelled { self?.persist() } }
  }
  private func persist() {
    do {
      let saved = try store.save(memory)
      if saved != memory { memory = saved; Task { await refresh() } }      // sync brought something from another device
    } catch { problem = (error as? ATError)?.message ?? "The story notes could not be saved. \(error.localizedDescription)" }
  }
}

extension StoryElement { var isKept: Bool { call == .confirmed || nameIsWriters } }
