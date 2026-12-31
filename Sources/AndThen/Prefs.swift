import ATCore
import ATStore
import ATStudio
import Foundation
import Observation

enum SyncChoice: String, CaseIterable { case off, folder, drive }

/// Per-person settings. A run with ANDTHEN_HOME set gets its own suite so tests never touch the real one.
@MainActor @Observable final class Prefs {
  @ObservationIgnored let store: UserDefaults
  static let isTest = !(ProcessInfo.processInfo.environment["ANDTHEN_HOME"] ?? "").isEmpty

  var paper: Paper { didSet { store.set(paper.rawValue, forKey: "paper") } }
  var chosenPaper: Bool { didSet { store.set(chosenPaper, forKey: "chosenPaper") } }
  /// How far the first run has come; the two quiet questions asked; lenses already taught; chapters already offered as reels.
  var step: Beginning { didSet { store.set(step.rawValue, forKey: "beginning") } }
  @ObservationIgnored var asked: Int { didSet { store.set(asked, forKey: "beginningAsked") } }
  @ObservationIgnored var taught: [String] { didSet { store.set(taught, forKey: "taught") } }
  @ObservationIgnored var playable: [String] { didSet { store.set(playable, forKey: "playable") } }
  var stripOn: Bool { didSet { store.set(stripOn, forKey: "stripOn") } }
  var autoDraw: Bool { didSet { store.set(autoDraw, forKey: "autoDraw") } }
  /// Whether the story is read along after a pause.
  var readAlong: Bool { didSet { store.set(readAlong, forKey: "readAlong") } }
  /// Whether voice notes are sorted by the assistant, and the language they are in.
  var tagVoices: Bool { didSet { store.set(tagVoices, forKey: "tagVoices") } }
  var voiceLanguage: String { didSet { store.set(voiceLanguage, forKey: "voiceLanguage") } }
  /// Whether to look for new versions of the app by itself.
  var updates: Bool { didSet { store.set(updates, forKey: "updates") } }
  var sounds: Bool { didSet { store.set(sounds, forKey: "sounds") } }
  var textScale: Double { didSet { store.set(textScale, forKey: "textScale") } }
  var face: String { didSet { store.set(face, forKey: "face") } }
  var model: ModelSettings { didSet { store.set(try? JSONEncoder().encode(model), forKey: "model"); modelBox.set(model) } }
  var sync: SyncChoice { didSet { store.set(sync.rawValue, forKey: "sync") } }
  var syncFolder: String { didSet { store.set(syncFolder, forKey: "syncFolder") } }
  var driveClient: String { didSet { store.set(driveClient, forKey: "driveClient") } }
  var lastSync: Date? { didSet { store.set(lastSync, forKey: "lastSync") } }
  @ObservationIgnored let papersSince: Date
  @ObservationIgnored let paperBefore: Paper
  @ObservationIgnored let modelBox: Locked<ModelSettings>

  init() {
    if Prefs.isTest {
      var h: UInt64 = 5381
      for b in ATPaths.root.standardizedFileURL.path.utf8 { h = h &* 33 &+ UInt64(b) }
      store = UserDefaults(suiteName: "andthen.test.\(String(h, radix: 36))") ?? .standard
    } else { store = .standard }
    store.register(defaults: ["stripOn": true, "autoDraw": true, "readAlong": true, "tagVoices": true, "updates": true, "textScale": 1.0])
    paper = Paper(rawValue: store.string(forKey: "paper") ?? "") ?? .office
    chosenPaper = store.bool(forKey: "chosenPaper")
    // Until 0.1.4 every piece shared one page. The older pieces stay on the one they had then.
    if store.object(forKey: "papersSince") == nil { store.set(Date(), forKey: "papersSince"); store.set((Paper(rawValue: store.string(forKey: "paper") ?? "") ?? .office).rawValue, forKey: "paperBefore") }
    papersSince = store.object(forKey: "papersSince") as? Date ?? .distantPast
    paperBefore = Paper(rawValue: store.string(forKey: "paperBefore") ?? "") ?? .office
    let past = store.bool(forKey: "chosenPaper")
    var s = (store.object(forKey: "beginning") as? Int).flatMap(Beginning.init) ?? (past ? .done : .page)
    if s == .drawing { s = .going } else if s == .eyes { s = .done }   // closed in the middle: pick up from the writing
    step = s
    asked = store.integer(forKey: "beginningAsked"); taught = store.stringArray(forKey: "taught") ?? []; playable = store.stringArray(forKey: "playable") ?? []
    stripOn = store.bool(forKey: "stripOn"); autoDraw = store.bool(forKey: "autoDraw"); readAlong = store.bool(forKey: "readAlong"); sounds = store.bool(forKey: "sounds"); updates = store.bool(forKey: "updates")
    tagVoices = store.bool(forKey: "tagVoices"); voiceLanguage = store.string(forKey: "voiceLanguage") ?? Hearing.usual()
    textScale = store.double(forKey: "textScale"); face = store.string(forKey: "face") ?? ""
    let m = store.data(forKey: "model").flatMap { try? JSONDecoder().decode(ModelSettings.self, from: $0) } ?? ModelSettings()
    model = m; modelBox = Locked(m)
    sync = SyncChoice(rawValue: store.string(forKey: "sync") ?? "") ?? .off
    syncFolder = store.string(forKey: "syncFolder") ?? ""
    driveClient = store.string(forKey: "driveClient") ?? ""
    lastSync = store.object(forKey: "lastSync") as? Date
  }

  /// Runs with ANDTHEN_HOME keep their secrets apart from the person's own.
  static func keychain(_ what: String) -> Keychain { Keychain(service: (isTest ? "And Then Test " : "And Then ") + what) }
  /// The key the app itself is registered with at Google, put in when a release is built. A copy built from source has none, and asks for one.
  static let builtIn: (id: String, secret: String)? = {
    guard let id = Bundle.main.object(forInfoDictionaryKey: "ATGoogleClient") as? String, !id.isEmpty else { return nil }
    return (id, Bundle.main.object(forInfoDictionaryKey: "ATGoogleSecret") as? String ?? "")
  }()
  /// Somebody who already set up a key of their own keeps it.
  var ownKey: Bool { !driveClient.isEmpty || Prefs.builtIn == nil }
  var driveKey: (id: String, secret: String) { ownKey ? (driveClient, driveSecret()) : Prefs.builtIn! }
  @ObservationIgnored private var secret: (client: String, value: String)?
  /// The client secret lives in the keychain, and is read only when Google Drive is used. One left in the settings by an earlier version is moved.
  func driveSecret() -> String {
    if let s = secret, s.client == driveClient { return s.value }
    guard !driveClient.isEmpty else { return "" }
    if let old = store.string(forKey: "driveSecret"), !old.isEmpty { do { try setDriveSecret(old) } catch { return old } }
    let v = ((try? Prefs.keychain("Google Client").get(driveClient)) ?? nil) ?? ""
    secret = (driveClient, v)
    return v
  }
  func setDriveSecret(_ v: String) throws {
    try Prefs.keychain("Google Client").set(v, for: driveClient)
    secret = (driveClient, v); store.removeObject(forKey: "driveSecret")
  }

  /// Agents keep the colour they were first given.
  func slot(for author: String) -> Int {
    if author == "claude" { return 0 }
    var d = store.dictionary(forKey: "agentSlots") as? [String: Int] ?? [:]
    if let s = d[author] { return s }
    let s = 1 + d.count; d[author] = s; store.set(d, forKey: "agentSlots")
    return s
  }
}

final class Locked<T>: @unchecked Sendable {
  private var v: T; private let lock = NSLock()
  init(_ v: T) { self.v = v }
  func get() -> T { lock.lock(); defer { lock.unlock() }; return v }
  func set(_ n: T) { lock.lock(); v = n; lock.unlock() }
}
