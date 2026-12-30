#if os(macOS)      // disk images, signatures and swapping apps
import CryptoKit
import Foundation
import Network
import Testing
import ATCore
@testable import ATStore

/// Stands in for the releases page on GitHub.
private final class FakeReleases: @unchecked Sendable {
  private let listener: NWListener, answers: [String: Data]
  var url: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/releases")! }
  init(latest: String, files: [String: Data] = [:]) async throws {
    let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    var a = files.mapValues { Data("HTTP/1.1 200 OK\r\nContent-Length: \($0.count)\r\nConnection: close\r\n\r\n".utf8) + $0 }
    a["/releases/latest"] = Data("HTTP/1.1 302 Found\r\nLocation: \(latest)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
    answers = a; listener = try NWListener(using: p)
    listener.newConnectionHandler = { [a] c in
      c.start(queue: .global())
      c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { d, _, _, _ in
        let path = String(decoding: d ?? Data(), as: UTF8.self).split(separator: " ").dropFirst().first.map(String.init) ?? ""
        c.send(content: a[path] ?? Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { _ in c.cancel() })
      }
    }
    await withCheckedContinuation { (k: CheckedContinuation<Void, Never>) in
      listener.stateUpdateHandler = { [listener] s in if case .ready = s { listener.stateUpdateHandler = nil; k.resume() } }
      listener.start(queue: .global())
    }
  }
  deinit { listener.cancel() }
}

@discardableResult private func tool(_ path: String, _ args: String...) throws -> Int32 {
  let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
  try p.run(); p.waitUntilExit(); return p.terminationStatus
}
private func folder() throws -> URL { let u = FileManager.default.temporaryDirectory.appendingPathComponent("updater-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
/// A tiny signed app with a version, enough to be swapped.
private func makeApp(_ at: URL, _ version: String, id: String = "com.andthen.app") throws {
  let mac = at.appendingPathComponent("Contents/MacOS"); try FileManager.default.createDirectory(at: mac, withIntermediateDirectories: true)
  try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: mac.appendingPathComponent("AndThen"))
  let info: NSDictionary = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "AndThen", "CFBundlePackageType": "APPL"]
  try info.write(to: at.appendingPathComponent("Contents/Info.plist"))
  try #require(tool("/usr/bin/codesign", "--force", "--sign", "-", at.path) == 0)
}
private func makeDisk(_ version: String, id: String = "com.andthen.app") throws -> Data {
  let d = try folder(); defer { try? FileManager.default.removeItem(at: d) }
  let src = d.appendingPathComponent("src"); try makeApp(src.appendingPathComponent("And Then.app"), version, id: id)
  let out = d.appendingPathComponent("x.dmg")
  try #require(tool("/usr/bin/hdiutil", "create", "-quiet", "-srcfolder", src.path, "-volname", "Updater Test", "-format", "UDZO", out.path) == 0)
  return try Data(contentsOf: out)
}
private let good012 = Result { try makeDisk("0.1.2") }
private func sum(_ d: Data) -> Data { Data((SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() + "  And-Then.dmg\n").utf8) }
private func version(_ app: URL) -> String? { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }
private func inside(_ d: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: d.path).sorted() }
private func eventually(_ t: () throws -> Bool) async throws -> Bool { for _ in 0..<100 { if try t() { return true }; try await Task.sleep(nanoseconds: 100_000_000) }; return false }

@Suite(.serialized) struct UpdaterTests {
  @Test func knowsWhatIsNewer() {
    #expect(Updater.isNewer("0.1.2", than: "0.1.1") && Updater.isNewer("0.1.10", than: "0.1.9") && Updater.isNewer("1.0", than: "0.9.9"))
    #expect(!Updater.isNewer("0.1.1", than: "0.1.1") && !Updater.isNewer("0.1", than: "0.1.0") && !Updater.isNewer("0.1.0", than: "0.1.1"))
    for bad in ["", "1", "0.2.0-beta", "../../x", "0..1", "9999999.0", "١.٢"] { #expect(!Updater.isNewer(bad, than: "0.1.0")) }
  }
  @Test func readsTheLatest() async throws {
    let app = URL(fileURLWithPath: "/tmp/And Then.app")
    func ask(_ to: String, _ now: String) async throws -> String? { let f = try await FakeReleases(latest: to); return try await Updater(app: app, current: now, releases: f.url).check() }
    #expect(try await ask("https://github.com/x/y/releases/tag/v0.1.3", "0.1.2") == "0.1.3")
    #expect(try await ask("https://github.com/x/y/releases/tag/v0.1.2", "0.1.2") == nil)
    #expect(try await ask("https://github.com/x/y/releases/tag/v0.1.1", "0.1.2") == nil)
    await #expect(throws: ATError.self) { try await ask("https://github.com/login", "0.1.2") }
  }
  @Test func replacesTheAppAfterItQuits() async throws {
    let d = try folder(); defer { try? FileManager.default.removeItem(at: d) }
    let app = d.appendingPathComponent("And Then.app"); try makeApp(app, "0.1.1")
    let dmg = try good012.get(), f = try await FakeReleases(latest: "", files: ["/releases/download/v0.1.2/And-Then.dmg": dmg, "/releases/download/v0.1.2/And-Then.dmg.sha256": sum(dmg)])
    let u = Updater(app: app, current: "0.1.1", releases: f.url), r = try await u.prepare("0.1.2")
    #expect(version(app) == "0.1.1" && version(r.folder) == "0.1.2")
    let running = Process(); running.executableURL = URL(fileURLWithPath: "/bin/sleep"); running.arguments = ["30"]; try running.run()
    try u.swap(r, after: running.processIdentifier, reopen: false)
    try await Task.sleep(nanoseconds: 600_000_000)
    #expect(version(app) == "0.1.1")          // still open, so still the old one
    running.terminate()
    #expect(try await eventually { try version(app) == "0.1.2" && inside(d) == ["And Then.app"] })
    #expect(try tool("/usr/bin/codesign", "--verify", "--strict", "--deep", app.path) == 0)
  }
  @Test func refusesWhatIsNotRight() async throws {
    let d = try folder(); defer { try? FileManager.default.removeItem(at: d) }
    let app = d.appendingPathComponent("And Then.app"); try makeApp(app, "0.1.1")
    let good = try good012.get(), other = try makeDisk("0.1.2", id: "com.somebody.else"), junk = Data("not a disk".utf8)
    let dmg = "/releases/download/v0.1.2/And-Then.dmg"
    for files in [[dmg: good, dmg + ".sha256": sum(junk)], [dmg: good], [dmg + ".sha256": sum(good)], [dmg: junk, dmg + ".sha256": sum(junk)], [dmg: other, dmg + ".sha256": sum(other)]] {
      let f = try await FakeReleases(latest: "", files: files)
      await #expect(throws: ATError.self) { try await Updater(app: app, current: "0.1.1", releases: f.url).prepare("0.1.2") }
      #expect(version(app) == "0.1.1"); #expect(try inside(d) == ["And Then.app"])
    }
    let f = try await FakeReleases(latest: "", files: ["/releases/download/v0.1.3/And-Then.dmg": good, "/releases/download/v0.1.3/And-Then.dmg.sha256": sum(good)])
    await #expect(throws: ATError.self) { try await Updater(app: app, current: "0.1.1", releases: f.url).prepare("0.1.3") }     // says 0.1.2 inside
    #expect(try inside(d) == ["And Then.app"])
  }
  @Test func putsTheOldOneBack() async throws {
    let d = try folder(); defer { try? FileManager.default.removeItem(at: d) }
    let app = d.appendingPathComponent("And Then.app"); try makeApp(app, "0.1.1")
    let gone = Process(); gone.executableURL = URL(fileURLWithPath: "/usr/bin/true"); try gone.run(); gone.waitUntilExit()
    try Updater(app: app, current: "0.1.1").swap(.init(version: "0.1.2", folder: d.appendingPathComponent("missing")), after: gone.processIdentifier, reopen: false)
    try await Task.sleep(nanoseconds: 800_000_000)
    #expect(version(app) == "0.1.1"); #expect(try inside(d) == ["And Then.app"])
  }
  @Test func handsOverSecretsOnce() throws {
    let d = try folder(); defer { try? FileManager.default.removeItem(at: d) }
    let h = Handover(name: "t", folder: d), s = [Handover.Secret(service: "And Then X", account: "a", value: "v")]
    try h.leave(s)
    let f = d.appendingPathComponent("com.andthen.handover.t")
    #expect(try FileManager.default.attributesOfItem(atPath: f.path)[.posixPermissions] as? Int == 0o600)
    #expect(h.take() == s && h.take().isEmpty); #expect(try inside(d).isEmpty)
    try h.leave(s); try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: f.path)
    #expect(h.take().isEmpty); #expect(try inside(d).isEmpty)          // somebody else could have read or written it
    try h.leave([]); #expect(try inside(d).isEmpty)
  }
  @Test func staysPutWhereItCannotWrite() throws {
    let d = try folder(); defer { try? FileManager.default.removeItem(at: d) }
    #expect(Updater(app: d.appendingPathComponent("And Then.app"), current: "0.1.1").canReplace)
    #expect(!Updater(app: d.appendingPathComponent("AppTranslocation/A/d/And Then.app"), current: "0.1.1").canReplace)
    #expect(!Updater(app: URL(fileURLWithPath: "/System/Applications/And Then.app"), current: "0.1.1").canReplace)
  }
}
#endif
