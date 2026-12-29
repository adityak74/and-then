import ATCore
import ATStore
import Foundation

extension Core {
  private static func digest(_ s: String) -> String { var h: UInt64 = 5381; for b in s.utf8 { h = h &* 33 &+ UInt64(b) }; return String(h, radix: 36) }
  static let isTest = !(ProcessInfo.processInfo.environment["ANDTHEN_HOME"] ?? "").isEmpty
  /// Runs with ANDTHEN_HOME keep their secrets apart from the person's own.
  private static func keychain(_ what: String) -> Keychain { Keychain(service: (isTest ? "And Then Test " : "And Then ") + what) }

  /// The key And Then is registered with at Google, which a release carries beside the program. A copy built from source has none.
  static let builtIn: (id: String, secret: String)? = {
    guard let d = try? Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent("google.json")), let o = try? JSONSerialization.jsonObject(with: d) as? [String: String],
          let id = o["client"], !id.isEmpty else { return nil }
    return (id, o["secret"] ?? "")
  }()
  /// `client`: the person's own key, or nothing for the built-in one.
  private func auth(_ p: Params) throws -> (DriveAuth, URL) {
    let own = p.maybe("client") ?? "", key: (id: String, secret: String)
    if own.isEmpty { guard let b = Self.builtIn else { throw ATError("Add your Google client ID in Settings first.") }; key = b }
    else { key = (own, (try Self.keychain("Google Client").get(own)) ?? "") }
    let state = ATPaths.root.appendingPathComponent("sync-drive-\(Self.digest(key.id)).json")
    // One of these for each key, so that the access token is asked for once and not at every call.
    let a = auths.withLock { all -> DriveAuth in
      if let a = all[key.id + key.secret] { return a }
      var e = GoogleEndpoints()
      if Self.isTest, let fake = ProcessInfo.processInfo.environment["ANDTHEN_FAKE_GOOGLE"].flatMap(URL.init(string:)) {      // only ever a test run, against a stand-in on this machine
        e.authorize = fake.appendingPathComponent("auth"); e.token = fake.appendingPathComponent("token"); e.revoke = fake.appendingPathComponent("revoke")
        e.drive = fake.appendingPathComponent("drive/v3"); e.upload = fake.appendingPathComponent("upload/drive/v3")
      }
      let a = DriveAuth(clientID: key.id, clientSecret: key.secret, openURL: { [weak self] u in self?.tell("browse", ["url": u.absoluteString]) }, endpoints: e, keychain: Self.keychain("Google Drive"))
      all[key.id + key.secret] = a
      return a
    }
    return (a, state)
  }

  static let syncQuick: [String: Quick] = [
    "driveBuiltIn": { _, _ in builtIn != nil },
    "driveSecret": { _, p in try keychain("Google Client").set(p.string("secret"), for: p.string("client")); return true },
    "driveHasSecret": { _, p in try !(keychain("Google Client").get(p.string("client")) ?? "").isEmpty },
    "driveSignedIn": { c, p in ((try? c.auth(p)) ?? nil)?.0.isSignedIn ?? false },
    "driveSignOut": { c, p in let (a, state) = try c.auth(p); a.signOut(); try? FileManager.default.removeItem(at: state); return true },
    "syncFolders": { _, _ in FolderRemote.suggestions().map { ["label": $0.label, "path": path($0.url)] } },
  ]
  static let syncSlow: [String: Slow] = [
    "driveSignIn": { c, p in try await c.auth(p).0.signIn(); return true },
    "driveAccount": { c, p in try await c.auth(p).0.account() },
    "drivePlace": { c, p in let r = try await DriveRemote(auth: c.auth(p).0).place(); var o: Object = ["page": r.page.absoluteString]; o["inside"] = r.inside; return o },
    "driveChoose": { c, p in try await DriveRemote(auth: c.auth(p).0).choosePlace(account: p.string("account")); return true },
    "sync": { c, p in
      let remote: RemoteStore, state: URL
      switch try p.string("with") {
      case "folder":
        let f = p.maybe("folder") ?? ""
        guard !f.isEmpty else { throw ATError("Choose a folder to sync with in Settings.") }
        remote = FolderRemote(folder: URL(fileURLWithPath: f, isDirectory: true)); state = ATPaths.root.appendingPathComponent("sync-\(digest(f)).json")
      case "drive":
        let (a, s) = try c.auth(p)
        guard a.isSignedIn else { throw ATError("Connect Google Drive in Settings to sync.") }
        remote = DriveRemote(auth: a); state = s
      default: throw ATError("Nothing to sync with.")
      }
      let r = try await SyncEngine(library: c.store.library, remote: remote, stateFile: state).sync()
      return ["pushed": r.pushed, "pulled": r.pulled, "conflicts": r.conflicts.count]
    },
  ]
}
final class Guarded<T>: @unchecked Sendable {
  private var v: T
  private let lock = NSLock()
  init(_ v: T) { self.v = v }
  func withLock<R>(_ f: (inout T) throws -> R) rethrows -> R { lock.lock(); defer { lock.unlock() }; return try f(&v) }
}
