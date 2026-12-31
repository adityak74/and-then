import Foundation

/// What people call the machine they write on.
public enum Machine {
  #if os(Windows)
  public static let name = "PC", this = "this PC"
  #else
  public static let name = "Mac", this = "this Mac"
  #endif
}

/// Where things live. ANDTHEN_HOME overrides the root, so tests and agents never touch the real library.
public enum ATPaths {
  public static var root: URL {
    if let p = ProcessInfo.processInfo.environment["ANDTHEN_HOME"], !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
    return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("And Then", isDirectory: true)
  }
  public static var library: URL { root.appendingPathComponent("Library", isDirectory: true) }
  public static var hooks: URL { root.appendingPathComponent("hooks", isDirectory: true) }
  public static var reels: URL { root.appendingPathComponent("Reels", isDirectory: true) }
  /// Unix sockets have a 104-byte path limit; fall back to a hashed name in NSTemporaryDirectory when longer.
  public static var socket: URL {
    let u = root.appendingPathComponent("agent.sock")
    if u.path.utf8.count < 100 { return u }
    var h: UInt64 = 5381
    for b in u.path.utf8 { h = h &* 33 &+ UInt64(b) }
    return URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("at-\(String(h, radix: 36)).sock")
  }
}

/// ATStore implements this as `final class DiskStore: DraftStore` with `init(library: URL = ATPaths.library)`. Thread-safe.
public protocol DraftStore: AnyObject {
  func projects() throws -> [Project]                               // newest modified first
  func create(title: String, kind: WorkKind, text: String) throws -> Project
  func save(_ project: Project) throws                              // metadata only
  func text(of id: String) throws -> String
  func saveText(_ text: String, for id: String) throws              // atomic; also bumps modified and takes snapshots when due
  func panels(of id: String) throws -> [Panel]
  func savePanels(_ panels: [Panel], for id: String) throws
  func panelFolder(of id: String) -> URL
  func notes(of id: String) throws -> [Note]
  func saveNotes(_ notes: [Note], for id: String) throws
  func voices(of id: String) throws -> [VoiceNote]
  func saveVoices(_ voices: [VoiceNote], for id: String) throws
  func voiceFolder(of id: String) -> URL
  func snapshots(of id: String) throws -> [Snapshot]                // newest first
  func snapshotText(_ snapshot: Snapshot, of id: String) throws -> String
  func takeSnapshot(of id: String, reason: String) throws
  func trash(_ id: String) throws                                   // moves to Library/.trash, never deletes
}
public struct Snapshot: Codable, Identifiable, Equatable, Sendable {
  public var id: String, date: Date, words: Int, reason: String
  public init(id: String, date: Date, words: Int, reason: String) { self.id = id; self.date = date; self.words = words; self.reason = reason }
}

/// ATStudio implements this as `final class Studio: StudioServing` with `init(settings: @escaping @Sendable () -> ModelSettings)`.
public protocol StudioServing: AnyObject, Sendable {
  func look(_ request: LensRequest) async throws -> LensResult
  /// Draws one beat. Returns the panel and any new or updated cast entries.
  func draw(beat: Beat, project: Project, before: String, style: PanelStyle) async throws -> (panel: Panel, cast: [CastEntry])
  /// Short human sentence: ready, or what is missing.
  func status() async -> (ready: Bool, message: String)
}

/// Everything an agent may ask of the running app. AndThen implements it; ATBridge exposes it over the socket and MCP.
/// `params`/results are JSON objects. There is deliberately no method that writes into the draft.
public protocol AgentHost: AnyObject, Sendable {
  func handle(method: String, params: [String: Any], agent: String) async throws -> [String: Any]
}
/// ATBridge implements `final class BridgeServer { init(socket: URL = ATPaths.socket, host: AgentHost); func start() throws; func stop(); func emit(_ event: AgentEvent) }`.
public struct AgentEvent: Sendable {
  public enum Name: String, CaseIterable, Sendable {
    case projectOpened = "project.opened", textSettled = "text.settled", panelDrawn = "panel.drawn", panelFailed = "panel.failed"
    case lensOpened = "lens.opened", lensResult = "lens.result", noteAdded = "note.added", noteResolved = "note.resolved", reelReady = "reel.ready"
    case voiceHeard = "voice.heard"      // payload: id, voice_id, text
    case writerAsked = "writer.asked"    // payload: note_id, to ("" for anyone), text, quote
  }
  public var name: Name
  public var payload: [String: String]
  public init(_ name: Name, _ payload: [String: String] = [:]) { self.name = name; self.payload = payload }
}
