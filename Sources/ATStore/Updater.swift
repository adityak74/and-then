#if os(macOS)      // it swaps one .app for another; Windows has an installer for that, see windows/App/Updates.cs
import ATCore
import CryptoKit
import Foundation

/// Finds a newer release on GitHub, gets it ready beside the running app, and swaps the two once the app has quit.
/// It asks for one public page and sends nothing about the person or their writing.
public struct Updater: Sendable {
  public static let releases = URL(string: "https://github.com/adityak74/and-then/releases")!
  /// A new version that has been downloaded and checked, waiting next to the app it will replace.
  public struct Ready: Sendable, Equatable { public let version: String, folder: URL }

  let releases: URL, app: URL, current: String, session: URLSession
  public init(app: URL, current: String, releases: URL = Updater.releases, session: URLSession = URLSession(configuration: .ephemeral)) {
    self.app = app.standardizedFileURL; self.current = current; self.releases = releases; self.session = session
  }

  static func numbers(_ v: String) -> [Int]? {
    let p = v.split(separator: ".", omittingEmptySubsequences: false).map { $0.count < 7 && $0.allSatisfy { ("0"..."9").contains($0) } ? Int($0) : nil }
    return (2...4).contains(p.count) && !p.contains(nil) ? p.compactMap { $0 } : nil
  }
  public static func isNewer(_ a: String, than b: String) -> Bool {
    guard var x = numbers(a), var y = numbers(b) else { return false }
    while x.count < y.count { x.append(0) }; while y.count < x.count { y.append(0) }
    return y.lexicographicallyPrecedes(x)
  }

  /// The newest version, if it is newer than this one. GitHub answers "latest" by pointing at the release's own page.
  public func check() async throws -> String? {
    var r = URLRequest(url: releases.appendingPathComponent("latest"), timeoutInterval: 20); r.httpMethod = "HEAD"
    let (_, answer) = try await session.data(for: r, delegate: StayPut())
    guard let h = answer as? HTTPURLResponse, (300..<400).contains(h.statusCode), let to = h.value(forHTTPHeaderField: "Location").flatMap(URL.init(string:)),
          to.deletingLastPathComponent().lastPathComponent == "tag", to.lastPathComponent.hasPrefix("v") else { throw ATError("GitHub did not say which version is the latest. Try again later.") }
    let v = String(to.lastPathComponent.dropFirst())
    return Updater.isNewer(v, than: current) ? v : nil
  }

  /// False for a copy opened straight from the disk image or the Downloads folder, or in a folder this person may not change.
  public var canReplace: Bool {
    let up = app.deletingLastPathComponent().path
    return app.pathExtension == "app" && !app.path.contains("/AppTranslocation/") && FileManager.default.isWritableFile(atPath: up)
  }

  private static let mark = ".And Then.update."
  /// Clears away new versions that were never put in place.
  public func tidy() {
    let up = app.deletingLastPathComponent()
    for n in (try? FileManager.default.contentsOfDirectory(atPath: up.path)) ?? [] where n.hasPrefix(Updater.mark) { try? FileManager.default.removeItem(at: up.appendingPathComponent(n)) }
  }

  /// Downloads `version`, checks it against its checksum, its signature and its own name and number, and leaves it next to the app.
  public func prepare(_ version: String) async throws -> Ready {
    guard Updater.numbers(version) != nil, canReplace else { throw ATError("And Then cannot replace itself where it is. Move it to Applications first.") }
    tidy()
    let fm = FileManager.default, from = releases.appendingPathComponent("download/v\(version)")
    let work = fm.temporaryDirectory.appendingPathComponent("andthen-update-\(UUID().uuidString)")
    try fm.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: work) }
    let (sum, a) = try await session.data(from: from.appendingPathComponent("And-Then.dmg.sha256"))
    let want = String(decoding: sum.prefix(64), as: UTF8.self).lowercased()
    guard Updater.fine(a), want.count == 64, want.allSatisfy(\.isHexDigit) else { throw ATError("The new version is not ready to download yet. Try again later.") }
    let (got, b) = try await session.download(from: from.appendingPathComponent("And-Then.dmg"))
    let disk = work.appendingPathComponent("And-Then.dmg")
    try fm.moveItem(at: got, to: disk)
    guard Updater.fine(b) else { throw ATError("The new version is not ready to download yet. Try again later.") }
    guard try Updater.digest(disk) == want else { throw ATError("The download does not match its checksum, so it was not installed. Try again later.") }

    let mount = work.appendingPathComponent("disk"), new = app.deletingLastPathComponent().appendingPathComponent(Updater.mark + UUID().uuidString)
    do {
      try await Updater.run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-readonly", "-mountpoint", mount.path, disk.path])
      do { try await Updater.run("/usr/bin/ditto", [mount.appendingPathComponent("And Then.app").path, new.path]) } catch { try? await Updater.run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path]); throw error }
      try? await Updater.run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path])
      try await Updater.run("/usr/bin/codesign", ["--verify", "--strict", "--deep", new.path])
      let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
      guard info?["CFBundleIdentifier"] as? String == "com.andthen.app", info?["CFBundleShortVersionString"] as? String == version else { throw ATError("") }
    } catch { try? fm.removeItem(at: new); throw ATError("The new version could not be opened, so nothing was changed. Try again later.") }
    return Ready(version: version, folder: new)
  }

  /// Starts a small helper that waits for `pid` to quit, swaps the apps and, if asked, opens the new one. If anything goes wrong the old one is put back.
  public func swap(_ r: Ready, after pid: Int32, reopen: Bool, home: String? = nil) throws {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
    let old = app.deletingLastPathComponent().appendingPathComponent(Updater.mark + "old." + UUID().uuidString)
    p.arguments = ["-c", Updater.helper, "and-then-update", String(pid), app.path, r.folder.path, old.path, reopen ? "1" : "0", home ?? ""]
    p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    try p.run()
  }
  private static let helper = """
  n=0
  while kill -0 "$1" 2>/dev/null; do n=$((n+1)); [ $n -gt 300 ] && exit 1; sleep 0.1; done
  if [ -d "$3" ] && mv "$2" "$4"; then
    if mv "$3" "$2"; then rm -rf "$4"; else mv "$4" "$2"; fi
  fi
  [ "$5" = 1 ] || exit 0
  if [ -n "$6" ]; then open -n --env "ANDTHEN_HOME=$6" "$2"; else open "$2"; fi
  """

  private static func fine(_ r: URLResponse) -> Bool { (r as? HTTPURLResponse)?.statusCode == 200 }
  private static func digest(_ f: URL) throws -> String {
    let h = try FileHandle(forReadingFrom: f); defer { try? h.close() }
    var s = SHA256()
    while let d = try h.read(upToCount: 1 << 20), !d.isEmpty { s.update(data: d) }
    return s.finalize().map { String(format: "%02x", $0) }.joined()
  }
  private static func run(_ tool: String, _ args: [String]) async throws {
    try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
      let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
      p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
      p.terminationHandler = { p in if p.terminationStatus == 0 { k.resume() } else { k.resume(throwing: ATError("\(tool) stopped with \(p.terminationStatus).")) } }
      do { try p.run() } catch { p.terminationHandler = nil; k.resume(throwing: error) }
    }
  }
}

/// Reads where a page points without following it there.
private final class StayPut: NSObject, URLSessionTaskDelegate {
  func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
#endif
