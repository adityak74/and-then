import ATCore
import Foundation

/// A piece in the trash. `entry` is its folder's name there: the piece's id, with "~" and a few letters if it was trashed more than once.
public struct TrashedPiece: Identifiable, Sendable {
  public var entry: String, project: Project, words: Int, date: Date
  public var id: String { entry }
}
private extension String { var original: String { String(split(separator: "~").first ?? "") } }

/// The library as plain files: `<id>/project.json`, `draft.md` or `draft.fountain`, `panels/`, `notes.json`, `voice.json`, `voice/`, `snapshots/`.
/// The draft is the truth. Everything else can be rebuilt or salvaged around it.
public final class DiskStore: DraftStore, @unchecked Sendable {
  public let library: URL
  private let now: () -> Date
  private let locked: LibraryLock
  private let fm = FileManager.default
  /// Per project: the text this store last saw on disk, and the fullest text since the last snapshot.
  private var seen: [String: (hash: String, peak: String, peakWords: Int)] = [:]

  public init(library: URL = ATPaths.library, now: @escaping () -> Date = Date.init) {
    self.library = library; self.now = now
    locked = LibraryLock.of(library)
    for name in Files.children(staging) {                      // left by a crash mid-write
      let url = staging.appendingPathComponent(name)
      if let d = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d < Date().addingTimeInterval(-3600) { try? fm.removeItem(at: url) }
    }
  }

  // MARK: Places

  var staging: URL { library.appendingPathComponent(".tmp", isDirectory: true) }
  var trashFolder: URL { library.appendingPathComponent(".trash", isDirectory: true) }
  /// Lowercased ids in the trash, which sync must leave there. A piece that is also in the library (put back, or trashed twice) is not among them.
  var trashedIDs: Set<String> {
    let gone = Set(Files.children(trashFolder).filter(Files.isID).map { $0.lowercased().original })
    return gone.isEmpty ? gone : gone.filter { metadata($0) == nil }
  }

  private func folder(_ id: String) throws -> URL {
    guard Files.isID(id) else { throw ATError("\"\(id)\" is not a valid project id.") }
    let url = library.appendingPathComponent(id, isDirectory: true)
    guard Files.isFolder(url) else { throw ATError("There is no piece with the id \(id). List the projects to see what exists.") }
    return url
  }
  private func write(_ data: Data, _ url: URL) throws { try Files.write(data, to: url, staging: staging) }

  /// The draft that belongs to the project's kind, or the other one if that is what exists.
  private func draftURL(_ folder: URL, _ kind: WorkKind) -> URL {
    let own = folder.appendingPathComponent("draft.\(kind.fileExtension)")
    let other = folder.appendingPathComponent(kind == .screenplay ? "draft.md" : "draft.fountain")
    return !fm.fileExists(atPath: own.path) && fm.fileExists(atPath: other.path) ? other : own
  }

  // MARK: Projects

  public func projects() throws -> [Project] {
    try locked {
      guard fm.fileExists(atPath: library.path) else { return [] }
      return try fm.contentsOfDirectory(atPath: library.path)
        .filter { Files.isID($0) && Files.isFolder(library.appendingPathComponent($0)) }
        .compactMap { metadata($0) }.sorted { ($0.modified, $0.id) > ($1.modified, $1.id) }
    }
  }

  func project(_ id: String) -> Project? { locked { (try? folder(id)).flatMap { _ in metadata(id) } } }

  /// Reads project.json, saves what it can from a damaged one, and fills the gaps from the folder. nil when there is nothing to show.
  private func metadata(_ id: String, in place: URL? = nil) -> Project? {
    let dir = place ?? library.appendingPathComponent(id, isDirectory: true)
    let data = (try? Files.read(dir.appendingPathComponent("project.json"))) ?? nil
    if let data, var p = try? JSONDecoder().decode(Project.self, from: data) { p.id = id; return p }
    let drafts = ["draft.md", "draft.fountain"].map(dir.appendingPathComponent).filter { fm.fileExists(atPath: $0.path) }
    func date(_ url: URL, _ key: FileAttributeKey) -> Date { ((try? fm.attributesOfItem(atPath: url.path))?[key] as? Date) ?? .distantPast }
    let draft = drafts.max { date($0, .modificationDate) < date($1, .modificationDate) }
    guard data != nil || draft != nil || !snapshotFiles(dir).isEmpty else { return nil }
    let old = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
    func field<T: Decodable>(_ key: String, _ type: T.Type) -> T? {
      old[key].flatMap { try? JSONSerialization.data(withJSONObject: [$0]) }.flatMap { try? JSONDecoder().decode([T].self, from: $0) }?.first
    }
    let source = draft ?? dir
    return Project(id: id, title: field("title", String.self) ?? draft.flatMap { try? Files.read($0) }.map { Self.title(from: Files.text($0)) } ?? "Untitled",
                   kind: field("kind", WorkKind.self) ?? (draft?.pathExtension == "fountain" ? .screenplay : .story),
                   created: field("created", Date.self) ?? date(source, .creationDate), modified: field("modified", Date.self) ?? date(source, .modificationDate),
                   style: field("style", PanelStyle.self) ?? .midnightInk, cast: field("cast", [CastEntry].self) ?? [], finished: field("finished", Bool.self) ?? false, ended: field("ended", Date.self), paper: field("paper", String.self))
  }
  private static func title(from text: String) -> String {
    let line = text.split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespaces)) }.first { !$0.isEmpty }
    guard let line else { return "Untitled" }
    return line.count > 60 ? line.prefix(60).trimmingCharacters(in: .whitespaces) + "…" : line
  }

  public func create(title: String, kind: WorkKind, text: String) throws -> Project {
    try create(Project(title: title, kind: kind, created: now(), modified: now()), text: text)
  }
  func create(_ project: Project, text: String) throws -> Project {
    try locked {
      let dir = library.appendingPathComponent(project.id, isDirectory: true)
      try fm.createDirectory(at: dir, withIntermediateDirectories: true)
      try write(Data(text.utf8), dir.appendingPathComponent("draft.\(project.kind.fileExtension)"))
      try writeJSON(project, dir.appendingPathComponent("project.json"))
      return project
    }
  }

  /// Metadata only. `modified` never goes backwards, so a stale copy held by the app does no harm.
  public func save(_ project: Project) throws {
    try locked {
      let dir = try folder(project.id), old = metadata(project.id)
      var p = project
      if let old {
        p.modified = max(p.modified, old.modified)
        let from = draftURL(dir, old.kind), to = dir.appendingPathComponent("draft.\(p.kind.fileExtension)")
        if from != to, fm.fileExists(atPath: from.path) {      // the kind changed, so the file type does too
          if let stale = try Files.read(to) { try snapshot(Files.text(stale), dir, kind: p.kind, reason: "Before changing the kind") }
          guard Files.rename(from, over: to) == nil else { throw ATError("Could not change the kind of \"\(p.title)\".") }
        }
      }
      try writeJSON(p, dir.appendingPathComponent("project.json"))
    }
  }

  public func trash(_ id: String) throws {
    try locked {
      let dir = try folder(id)
      try fm.createDirectory(at: trashFolder, withIntermediateDirectories: true)
      var to = trashFolder.appendingPathComponent(id)
      if fm.fileExists(atPath: to.path) { to = trashFolder.appendingPathComponent("\(id)~\(UUID().uuidString.prefix(8))") }
      try Files.steady { try fm.moveItem(at: dir, to: to) }
      #if os(Windows)
      try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: to.path)
      #endif
      seen[id] = nil
    }
  }

  /// What can be put back, latest first.
  public func trashed() -> [TrashedPiece] {
    locked {
      Files.children(trashFolder).filter(Files.isID).compactMap { entry -> TrashedPiece? in
        let dir = trashFolder.appendingPathComponent(entry, isDirectory: true)
        guard Files.isFolder(dir), let p = metadata(entry.original, in: dir) else { return nil }
        let text = (try? Files.read(draftURL(dir, p.kind))).flatMap { $0 }.map(Files.text) ?? ""
        let date = Self.trashDate(dir) ?? p.modified
        return TrashedPiece(entry: entry, project: p, words: Beats.words(text), date: date)
      }.sorted { ($0.date, $0.entry) > ($1.date, $1.entry) }
    }
  }
  private static func trashDate(_ dir: URL) -> Date? {
    #if os(Windows)
    // Windows does not note when a folder was moved, so trash() leaves the time on the folder itself.
    (try? FileManager.default.attributesOfItem(atPath: dir.path))?[.modificationDate] as? Date
    #else
    (try? dir.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate
    #endif
  }
  /// Moves a piece back with everything it had. If its place is taken it comes back beside the other one, never over it.
  @discardableResult public func putBack(_ entry: String) throws -> Project {
    try locked {
      let from = trashFolder.appendingPathComponent(entry, isDirectory: true)
      guard Files.isID(entry), Files.isFolder(from), var p = metadata(entry.original, in: from) else { throw ATError("That piece is not in the trash any more.") }
      var to = library.appendingPathComponent(entry.original, isDirectory: true)
      if fm.fileExists(atPath: to.path) {
        if metadata(entry.original) != nil { p.id = UUID().uuidString.lowercased(); to = library.appendingPathComponent(p.id, isDirectory: true) }
        else { try Files.steady { try fm.moveItem(at: to, to: trashFolder.appendingPathComponent("\(entry.original)~\(UUID().uuidString.prefix(8))")) } }    // scraps without a draft
      }
      try Files.steady { try fm.moveItem(at: from, to: to) }
      if p.id != entry.original { try writeJSON(p, to.appendingPathComponent("project.json")) }
      seen[p.id] = nil
      return p
    }
  }

  // MARK: Text

  public func text(of id: String) throws -> String {
    try locked {
      let dir = try folder(id)
      guard let data = try Files.read(draftURL(dir, metadata(id)?.kind ?? .story)) else {
        // The draft file is gone. The latest snapshot is the best there is.
        return try snapshotFiles(dir).first.map { Files.text(try Data(contentsOf: $0.url)) } ?? ""
      }
      let text = Files.text(data)
      if seen[id] == nil { seen[id] = (Files.hash(data), text, Beats.words(text)) }
      return text
    }
  }

  public func saveText(_ text: String, for id: String) throws {
    try locked {
      let dir = try folder(id)
      var project = metadata(id) ?? Project(id: id, title: Self.title(from: text), kind: .story, created: now(), modified: now())
      let url = draftURL(dir, project.kind), data = Data(text.utf8), before = try Files.read(url)
      if before == data { return }
      let words = Beats.words(text)
      var peak = (text: text, words: words)
      if let before {
        let old = Files.text(before), oldWords = Beats.words(old), last = seen[id]
        var kept = false
        func keep(_ t: String, _ reason: String) throws { try snapshot(t, dir, kind: project.kind, reason: reason); kept = true }
        // Text removed a little at a time never trips the rule on one save, so also compare with the fullest recent text.
        if let last, last.peakWords > oldWords, Self.isLargeCut(from: last.peakWords, to: words) { try keep(last.peak, "Before a large cut") }
        if Self.isLargeCut(from: oldWords, to: words) || (oldWords >= 50 && Self.shareReplaced(before, data) > 0.3) { try keep(old, "Before a large cut") }
        else if let last, last.hash != Files.hash(before) { try keep(old, "Changed outside And Then") }
        else if oldWords > 0, abs(now().timeIntervalSince(snapshotFiles(dir).first?.date ?? .distantPast)) > 300 { try keep(old, "While writing") }
        if !kept, let last, last.peakWords > words { peak = (last.peak, last.peakWords) }
        if !kept, oldWords > peak.words { peak = (old, oldWords) }
      }
      try write(data, url)
      seen[id] = (Files.hash(data), peak.text, peak.words)
      project.modified = max(now(), project.modified)
      try writeJSON(project, dir.appendingPathComponent("project.json"))
    }
  }

  private static func isLargeCut(from old: Int, to new: Int) -> Bool { old >= 50 && Double(new) < Double(old) * 0.7 }
  /// How much of the old text lies between the first and last difference: catches pasting over most of a draft.
  private static func shareReplaced(_ old: Data, _ new: Data) -> Double {
    old.withUnsafeBytes { a in
      new.withUnsafeBytes { b in
        let n = min(a.count, b.count)
        var head = 0, tail = 0
        while head + 4096 <= n, memcmp(a.baseAddress! + head, b.baseAddress! + head, 4096) == 0 { head += 4096 }
        while head < n, a[head] == b[head] { head += 1 }
        while tail + 4096 <= n - head, memcmp(a.baseAddress! + a.count - tail - 4096, b.baseAddress! + b.count - tail - 4096, 4096) == 0 { tail += 4096 }
        while tail < n - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
        // Text put in without taking any out removes nothing.
        return a.isEmpty ? 0 : Double(a.count - head - tail) / Double(a.count)
      }
    }
  }

  // MARK: Panels and notes

  public func panels(of id: String) throws -> [Panel] { try locked { try list(folder(id).appendingPathComponent("panels/panels.json")) } }
  public func savePanels(_ panels: [Panel], for id: String) throws { try locked { try writeJSON(panels, folder(id).appendingPathComponent("panels/panels.json")) } }
  public func notes(of id: String) throws -> [Note] { try locked { try list(folder(id).appendingPathComponent("notes.json")) } }
  public func saveNotes(_ notes: [Note], for id: String) throws { try locked { try writeJSON(notes, folder(id).appendingPathComponent("notes.json")) } }

  public func voices(of id: String) throws -> [VoiceNote] { try locked { try list(folder(id).appendingPathComponent("voice.json")) } }
  public func saveVoices(_ voices: [VoiceNote], for id: String) throws { try locked { try writeJSON(voices, folder(id).appendingPathComponent("voice.json")) } }

  /// These exist after the call, so a recording or an agent's image can be put straight in.
  public func voiceFolder(of id: String) -> URL { place("voice", id) }
  public func panelFolder(of id: String) -> URL { place("panels", id) }
  private func place(_ name: String, _ id: String) -> URL {
    guard let dir = try? folder(id) else { return library.appendingPathComponent(Files.isID(id) ? id : ".invalid").appendingPathComponent(name, isDirectory: true) }
    let url = dir.appendingPathComponent(name, isDirectory: true)
    try? fm.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  /// Entries that no longer decode are skipped; the rest are kept.
  private func list<T: Decodable>(_ url: URL) throws -> [T] {
    guard let data = try Files.read(url) else { return [] }
    if let all = try? JSONDecoder().decode([T].self, from: data) { return all }
    return ((try? JSONSerialization.jsonObject(with: data)) as? [Any] ?? []).compactMap {
      (try? JSONSerialization.data(withJSONObject: [$0])).flatMap { try? JSONDecoder().decode([T].self, from: $0) }?.first
    }
  }

  /// Never overwrites something it cannot read without first setting it aside as `<name>.damaged-….json`.
  private func writeJSON<T: Codable>(_ value: T, _ url: URL) throws {
    if let old = try? Files.read(url), !old.isEmpty, (try? JSONDecoder().decode(T.self, from: old)) == nil { try setAside(old, url) }
    try write(Files.json(value), url)
  }
  func setAside(_ data: Data, _ url: URL) throws {
    let copy = url.deletingPathExtension().appendingPathExtension("damaged-\(Files.hash(data).prefix(8)).json")
    if !fm.fileExists(atPath: copy.path) { try write(data, copy) }
  }

  // MARK: Snapshots

  // A snapshot is one text file whose name holds the rest: "<milliseconds>~<words>~<reason>.md".
  private func snapshotFiles(_ dir: URL) -> [(url: URL, date: Date, snapshot: Snapshot)] {
    let folder = dir.appendingPathComponent("snapshots", isDirectory: true)
    return Files.children(folder).compactMap { name in
      let url = folder.appendingPathComponent(name), id = (name as NSString).deletingPathExtension
      let parts = id.split(separator: "~", maxSplits: 2, omittingEmptySubsequences: false)
      guard parts.count == 3, let ms = Double(parts[0]), let words = Int(parts[1]) else { return nil }
      let date = Date(timeIntervalSince1970: ms / 1000)
      return (url, date, Snapshot(id: id, date: date, words: words, reason: String(parts[2])))
    }.sorted { $0.date > $1.date }
  }

  public func snapshots(of id: String) throws -> [Snapshot] { try locked { try snapshotFiles(folder(id)).map(\.snapshot) } }
  public func snapshotText(_ snapshot: Snapshot, of id: String) throws -> String {
    try locked {
      guard let file = try snapshotFiles(folder(id)).first(where: { $0.snapshot.id == snapshot.id }) else { throw ATError("That earlier version is no longer there.") }
      return Files.text(try Data(contentsOf: file.url))
    }
  }
  public func takeSnapshot(of id: String, reason: String) throws {
    try locked {
      let kind = metadata(id)?.kind ?? .story
      try snapshot(text(of: id), folder(id), kind: kind, reason: reason, always: true)
    }
  }

  private func snapshot(_ text: String, _ dir: URL, kind: WorkKind, reason: String, always: Bool = false) throws {
    let files = snapshotFiles(dir), data = Data(text.utf8)
    if !always {
      if text.allSatisfy(\.isWhitespace) { return }
      if let last = files.first, (try? Data(contentsOf: last.url)) == data { return }
    }
    var ms = Int((now().timeIntervalSince1970 * 1000).rounded())
    let taken = Set(files.map { Int(($0.date.timeIntervalSince1970 * 1000).rounded()) })
    while taken.contains(ms) { ms += 1 }
    var label = "", bytes = 0
    for c in reason {
      let c: Character = c == "/" || c == ":" || c == "~" || c.isNewline || c == "\0" ? "-" : c
      #if os(Windows)
      if "*?\"<>|\\".contains(c) || c.unicodeScalars.contains(where: { $0.value < 32 }) { label.append("-"); bytes += 1; continue }
      #endif
      bytes += c.utf8.count
      if bytes > 120 { break }
      label.append(c)
    }
    try write(data, dir.appendingPathComponent("snapshots/\(ms)~\(Beats.words(text))~\(label).\(kind.fileExtension)"))
    thin(snapshotFiles(dir))
  }

  /// Everything for a day, then the last of each hour for a week, then the last of each day for good.
  private func thin(_ files: [(url: URL, date: Date, snapshot: Snapshot)]) {
    var kept = Set<Date>()
    for f in files {                                           // newest first
      let age = now().timeIntervalSince(f.date)
      guard age > 86_400 else { continue }
      let slot = Calendar.current.dateInterval(of: age > 7 * 86_400 ? .day : .hour, for: f.date)!.start
      if !kept.insert(slot).inserted { try? fm.removeItem(at: f.url) }
    }
  }

  // MARK: For sync

  /// Replaces one project file if it still holds what sync decided on. Returns false if the writer got there first.
  func replace(_ path: String, with data: Data, ifHash expected: String?) throws -> Bool {
    try locked {
      let url = try Files.resolve(path, in: library), parts = path.split(separator: "/"), id = String(parts[0])
      let old = try Files.read(url)
      guard !trashedIDs.contains(id.lowercased()), old.map(Files.hash) == expected else { return false }
      if let old, parts[1].hasPrefix("draft.") {
        try snapshot(Files.text(old), library.appendingPathComponent(id), kind: parts[1] == "draft.fountain" ? .screenplay : .story, reason: "Before sync")
      }
      try write(data, url)
      return true
    }
  }
}
