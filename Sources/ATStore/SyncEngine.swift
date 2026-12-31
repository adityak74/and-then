import ATCore
import Foundation

/// Somewhere else the library can live. Paths are relative, with "/" between parts.
public protocol RemoteStore: Sendable {
  func list() async throws -> [String: String]                 // relative path -> content version
  func read(_ path: String) async throws -> Data
  func write(_ path: String, _ data: Data) async throws
  var name: String { get }
}

public struct SyncReport: Sendable {
  public var pushed: Int
  public var pulled: [String]      // project ids whose files changed here
  public var conflicts: [String]   // paths, inside the library, of conflict copies
  public init(pushed: Int = 0, pulled: [String] = [], conflicts: [String] = []) { self.pushed = pushed; self.pulled = pulled; self.conflicts = conflicts }
}

/// The files that travel. Anything else on either side is ignored, which also keeps hostile paths out.
enum SyncPath {
  static let images: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "heic", "tiff", "svg"]
  static func isSyncable(_ path: String) -> Bool {
    let p = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard p.count >= 2, p.allSatisfy(Files.isID), p[0].lowercased() != "readable" else { return false }
    if p.count == 2 { return ["draft.md", "draft.fountain", "notes.json", "voice.json", "story.json", "project.json"].contains(p[1]) }
    if p.count == 3, p[1] == "voice" { return p[2].lowercased().hasSuffix(".m4a") }
    return p.count == 3 && p[1] == "panels" && (p[2] == "panels.json" || images.contains((p[2] as NSString).pathExtension.lowercased()))
  }
  /// Everything under `root` that travels. Never follows links or looks deeper than a project goes.
  static func all(in root: URL) -> [String] {
    Files.children(root).filter { Files.isID($0) && Files.isFolder(root.appendingPathComponent($0)) }.flatMap { id -> [String] in
      let dir = root.appendingPathComponent(id)
      func inside(_ name: String) -> [String] { let f = dir.appendingPathComponent(name); return Files.isFolder(f) ? Files.children(f).map { "\(id)/\(name)/\($0)" } : [] }
      return (Files.children(dir).map { "\(id)/\($0)" } + inside("panels") + inside("voice")).filter(isSyncable)
    }
  }
  /// Drafts first and project.json last, so a half-finished sync never shows a title without its text.
  static func order(_ path: String) -> (String, Int, String) {
    let file = path.split(separator: "/").last!
    let rank = file.hasPrefix("draft.") ? 0 : file == "panels.json" ? 2 : file == "notes.json" || file == "voice.json" || file == "story.json" ? 3 : file == "project.json" ? 4 : 1
    return (String(path.split(separator: "/")[0]), rank, path)
  }
  /// The key two spellings share on a disk that ignores case.
  static func fold(_ path: String) -> String { path.precomposedStringWithCanonicalMapping.lowercased() }
}

/// Two-way sync, decided file by file from what both sides held last time. It copies and never deletes.
public final class SyncEngine: @unchecked Sendable {
  private struct State: Codable {
    struct Entry: Codable { var hash: String, version: String }
    var remote = ""
    var files: [String: Entry] = [:]
    var projects: [String: Data] = [:]                         // last synced project.json, for merging field by field
    var readable: [String: String] = [:]
    var stories: [String: [String: String]]?                   // what the writer had decided about each story when it was last synced
  }
  private let store: DiskStore, remote: RemoteStore, stateFile: URL
  private let lock = NSLock()
  private var running: Task<SyncReport, Error>?
  /// Results of a run that failed part-way, reported with the next one that succeeds.
  private var unreported = SyncReport()

  public init(library: URL, remote: RemoteStore, stateFile: URL) {
    store = DiskStore(library: library); self.remote = remote; self.stateFile = stateFile
  }

  /// A call made while a sync is running joins it. One failing file does not hold up the others; the first error is thrown at the end.
  public func sync() async throws -> SyncReport {
    let task = lock.withLock { () -> Task<SyncReport, Error> in
      if let running { return running }
      let t = Task { defer { lock.withLock { running = nil } }; return try await run() }
      running = t
      return t
    }
    return try await task.value
  }

  private func run() async throws -> SyncReport {
    var state = (try? Data(contentsOf: stateFile)).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
    if state.remote != remote.name { state = State(remote: remote.name) }      // what we knew was about another place
    let versions = try await remote.list()
    var report = unreported, firstError: Error?, failures = 0

    // One spelling per file: ours if we have it. Clashing remote spellings are left alone.
    let local = SyncPath.all(in: store.library)
    var paths: [String: String] = [:]
    for p in local + versions.keys.filter(SyncPath.isSyncable).sorted() where paths[SyncPath.fold(p)] == nil { paths[SyncPath.fold(p)] = p }
    let localIDs = Dictionary(local.map { let id = String($0.split(separator: "/")[0]); return (id.lowercased(), id) }) { a, _ in a }
    var queue = paths.values.filter { p in let id = String(p.split(separator: "/")[0]); return localIDs[id.lowercased(), default: id] == id }
      .sorted { SyncPath.order($0) < SyncPath.order($1) }

    var i = 0
    while i < queue.count {
      do { queue += try await step(queue[i], versions, &state, &report); failures = 0 }
      catch {
        firstError = firstError ?? error; failures += 1
        if failures == 3 || error is CancellationError { break }              // the remote is gone, not one file
      }
      i += 1
    }
    if firstError == nil { do { try await writeReadable(versions, &state) } catch { firstError = error } }
    try Files.write(Files.json(state), to: stateFile, staging: stateFile.deletingLastPathComponent())
    unreported = firstError == nil ? SyncReport() : report
    if let firstError { throw firstError }
    return report
  }

  /// Settles one file. Returns new files (conflict copies) that should also go out in this run.
  private func step(_ path: String, _ versions: [String: String], _ state: inout State, _ report: inout SyncReport) async throws -> [String] {
    let id = String(path.split(separator: "/")[0]), isDraft = path.contains("/draft.")
    guard !store.trashedIDs.contains(id.lowercased()) else { return [] }
    let url = try Files.resolve(path, in: store.library)
    let onDisk = try Files.read(url), diskHash = onDisk.map(Files.hash), base = state.files[path], version = versions[path]
    // A damaged file counts as missing: it is not sent out, and a good copy may take its place.
    let mine = onDisk.flatMap { Self.isSound(path, $0) ? $0 : nil }, myHash = mine.map(Files.hash)

    func settled(_ data: Data, version: String?) {
      let hash = Files.hash(data)
      state.files[path] = .init(hash: hash, version: version ?? hash)
      if path.hasSuffix("/project.json") { state.projects[id] = data }
      if path.hasSuffix("/story.json"), let m = StoryMemory.read(data)?.memory { state.stories = (state.stories ?? [:]).merging([id: m.decisions]) { $1 } }
    }
    func push(_ data: Data) async throws { try await remote.write(path, data); settled(data, version: nil); report.pushed += 1 }
    func pull(_ data: Data, version: String?) throws -> Bool {
      if mine == nil, let onDisk { try store.setAside(onDisk, url) }
      guard try store.replace(path, with: data, ifHash: diskHash) else { return false }   // changed under us: next time
      settled(data, version: version)
      if !report.pulled.contains(id) { report.pulled.append(id) }
      return true
    }

    var theirs: Data?, theirHash: String?
    if let version {
      if version == myHash || version == base?.version { theirHash = version == myHash ? myHash : base?.hash }
      else {
        let data = try await remote.read(path)
        if Self.isSound(path, data) { theirs = data; theirHash = Files.hash(data) }
      }
    }
    func fetched() async throws -> Data? {
      if theirs == nil { theirs = try await remote.read(path) }
      return Self.isSound(path, theirs!) ? theirs : nil
    }

    if let mine, theirHash == nil { try await push(mine); return [] }
    if let mine, myHash == theirHash { settled(mine, version: version); return [] }
    guard theirHash != nil else { return [] }

    if mine == nil {
      // The draft may be here under its other file type, because the kind changed on one side.
      let twin = path.hasSuffix(".md") ? "\(id)/draft.fountain" : "\(id)/draft.md"
      if isDraft, let here = try Files.read(Files.resolve(twin, in: store.library)) {
        if theirHash == base?.hash { return [] }                // the old file, from before we changed the kind
        if Files.hash(here) != state.files[twin]?.hash {        // unsynced writing here: keep both
          guard let data = try await fetched() else { return [] }
          let copy = try conflictCopy(of: path, data, &report)
          settled(data, version: version)
          return copy
        }
      }
      if let data = try await fetched() { _ = try pull(data, version: version) }
      return []
    }
    if theirHash == base?.hash { try await push(mine!); return [] }
    guard let data = try await fetched() else { try await push(mine!); return [] }
    if myHash == base?.hash { _ = try pull(data, version: version); return [] }

    // Both changed.
    if isDraft {
      let copy = try conflictCopy(of: path, data, &report)
      try await push(mine!)
      return copy
    }
    let merged = Self.merge(path, mine: mine!, theirs: data, base: state.projects[id], decided: state.stories?[id])
    if merged.lost {
      let copy = "\(id)/conflicts/\(Files.hash(data).prefix(8))-\(path.split(separator: "/").last!)"
      try Files.write(data, to: Files.resolve(copy, in: store.library), staging: store.staging)
      report.conflicts.append(copy)
    }
    if merged.data != mine! { guard try pull(merged.data, version: version) else { return [] } }
    try await push(merged.data)
    return []
  }

  /// Keeps the other device's draft as its own piece. The id comes from the content, so a repeated run makes no second copy.
  private func conflictCopy(of path: String, _ data: Data, _ report: inout SyncReport) throws -> [String] {
    let id = String(path.split(separator: "/")[0]), h = Files.hash(Data("\(id)/\(Files.hash(data))".utf8)).map(String.init)
    let copyID = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { h[$0].joined() }.joined(separator: "-")
    guard store.project(copyID) == nil, !store.trashedIDs.contains(copyID) else { return [] }
    var p = store.project(id) ?? Project(title: "Untitled", kind: .story)
    p.id = copyID; p.title += " (from another device)"; p.created = Date(); p.modified = Date(); p.finished = false; p.ended = nil
    if path.hasSuffix(".fountain") { p.kind = .screenplay } else if p.kind == .screenplay { p.kind = .story }
    _ = try store.create(p, text: Files.text(data))
    let draft = "\(copyID)/draft.\(p.kind.fileExtension)"
    report.conflicts.append(draft)
    return [draft, "\(copyID)/project.json"]
  }

  static func isSound(_ path: String, _ data: Data) -> Bool {
    guard path.hasSuffix(".json") else { return true }
    let json = try? JSONSerialization.jsonObject(with: data)
    return path.hasSuffix("/project.json") || path.hasSuffix("/story.json") ? json is [String: Any] : json is [Any]
  }

  /// Metadata, notes and panels changed on both sides. Ours wins where the same thing changed twice; `lost` says something of theirs was dropped.
  private static func merge(_ path: String, mine: Data, theirs: Data, base: Data?, decided: [String: String]?) -> (data: Data, lost: Bool) {
    if path.hasSuffix("/story.json") {
      guard let a = StoryMemory.read(mine), let b = StoryMemory.read(theirs) else { return (mine, true) }
      let both = StoryMemory.combine(mine: a.memory, theirs: b.memory, base: decided)
      return ((try? Files.json(both.memory)) ?? mine, both.lost || a.damaged || b.damaged)
    }
    func object(_ d: Data?) -> Any? { d.flatMap { try? JSONSerialization.jsonObject(with: $0) } }
    func same(_ a: Any?, _ b: Any?) -> Bool { (a as? NSObject) == (b as? NSObject) }
    func data(_ o: Any) -> Data { (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? mine }
    if var a = object(mine) as? [String: Any], let b = object(theirs) as? [String: Any] {
      let was = object(base) as? [String: Any]
      var lost = false
      for (key, value) in b where !same(a[key], value) {
        if key == "modified", let x = a[key] as? Double, let y = value as? Double { a[key] = max(x, y) }
        else if a[key] == nil || (was != nil && same(a[key], was?[key])) { a[key] = value }
        else if was == nil || !same(value, was?[key]) { lost = true }
      }
      return (data(a), lost)
    }
    if var a = object(mine) as? [[String: Any]], let b = object(theirs) as? [[String: Any]] {
      let index = Dictionary(a.enumerated().compactMap { i, e in (e["id"] as? String).map { ($0, i) } }) { x, _ in x }
      var lost = false
      for item in b {
        guard let id = item["id"] as? String else { lost = true; continue }
        guard let i = index[id] else { a.append(item); continue }
        if same(a[i], item) { continue }
        // A note resolved on either device stays resolved.
        if a[i]["status"] as? String == "open", let s = item["status"] as? String { a[i]["status"] = s }
        var x = a[i], y = item
        x["status"] = nil; y["status"] = nil
        if !same(x, y) { lost = true }
      }
      return (data(a), lost)
    }
    return (mine, true)                                        // an image, or JSON of another shape
  }

  // MARK: Copies for people

  /// `Readable/<Title>.md`, so the folder makes sense to someone without the app. Written, never read back.
  private func writeReadable(_ versions: [String: String], _ state: inout State) async throws {
    var names = Set<String>()
    for p in try store.projects().sorted(by: { ($0.created, $0.id) < ($1.created, $1.id) }) {
      let text = try store.text(of: p.id)
      if text.allSatisfy(\.isWhitespace) { continue }
      var name = Self.fileName(p.title)
      if !names.insert(SyncPath.fold(name)).inserted { name += " (\(p.id.prefix(8)))"; names.insert(SyncPath.fold(name)) }
      let path = "Readable/\(name).\(p.kind.fileExtension)", data = Data(text.utf8), hash = Files.hash(data)
      if versions[path] == hash || (versions[path] != nil && state.readable[path] == hash) { continue }
      try await remote.write(path, data)
      state.readable[path] = hash
    }
  }
  static func fileName(_ title: String) -> String {
    var name = "", bytes = 0
    for c in title.precomposedStringWithCanonicalMapping {
      let bad = "/\\:*?\"<>|".contains(c) || c.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
      bytes += c.utf8.count
      if bytes > 150 { break }
      name.append(bad ? "-" : c)
    }
    name = name.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines))
    return name.isEmpty ? "Untitled" : name
  }
}
