import ATCore
import Foundation

/// A folder that some other app keeps in sync: Google Drive, iCloud Drive, Dropbox, or a shared disk.
public struct FolderRemote: RemoteStore {
  public let folder: URL
  public init(folder: URL) { self.folder = folder }
  public var name: String {
    #if os(Windows)
    Win.path(folder)
    #else
    (folder.path as NSString).abbreviatingWithTildeInPath
    #endif
  }

  /// An "And Then" folder inside each cloud folder on this Mac. It is created on the first sync.
  public static func suggestions() -> [(label: String, url: URL)] { suggestions(home: FileManager.default.homeDirectoryForCurrentUser) }
  static func suggestions(home: URL) -> [(label: String, url: URL)] {
    #if os(Windows)
    // Google Drive for desktop is a drive letter of its own unless it was set to mirror files into the home folder.
    var found: [(String, URL)] = "DEFGHIJKLMNOPQRSTUVWXYZ".map { ("Google Drive", URL(fileURLWithPath: "\($0):/My Drive", isDirectory: true)) }
    found.append(("Google Drive", home.appendingPathComponent("My Drive")))
    found += Files.children(home).filter { $0 == "OneDrive" || $0.hasPrefix("OneDrive - ") }.map { ($0, home.appendingPathComponent($0)) }
    found += [("Dropbox", home.appendingPathComponent("Dropbox")), ("iCloud Drive", home.appendingPathComponent("iCloudDrive"))]
    #else
    let cloud = home.appendingPathComponent("Library/CloudStorage")
    var found: [(String, URL)] = Files.children(cloud).compactMap { name in
      let url = cloud.appendingPathComponent(name)
      if name.hasPrefix("GoogleDrive-") { return ("Google Drive (\(name.dropFirst(12)))", url.appendingPathComponent("My Drive")) }
      return name.hasPrefix("Dropbox") ? ("Dropbox", url) : nil
    }
    found.append(("iCloud Drive", home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")))
    if !found.contains(where: { $0.0 == "Dropbox" }) { found.append(("Dropbox", home.appendingPathComponent("Dropbox"))) }
    #endif
    return found.filter { var dir: ObjCBool = false; return FileManager.default.fileExists(atPath: $0.1.path, isDirectory: &dir) && dir.boolValue }
      .map { (label: $0.0, url: $0.1.appendingPathComponent("And Then", isDirectory: true)) }
  }

  public func list() async throws -> [String: String] {
    let fm = FileManager.default
    if !fm.fileExists(atPath: folder.path) {
      // Creating the parent too would hide an unplugged disk or a signed-out cloud app.
      guard fm.fileExists(atPath: folder.deletingLastPathComponent().path) else { throw ATError("The sync folder \(name) is not there. Check that its disk or cloud app is connected.") }
      try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    }
    _ = try fm.contentsOfDirectory(atPath: folder.path)        // an unreadable folder is an error, not an empty one
    let readable = folder.appendingPathComponent("Readable")
    let copies = Files.isFolder(readable) ? Files.children(readable).filter(Files.isID).map { "Readable/\($0)" } : []
    var result: [String: String] = [:]
    for path in SyncPath.all(in: folder) + copies {
      let url = folder.appendingPathComponent(path)
      if Files.kind(url) == .file { result[path] = Files.hash(try Data(contentsOf: url)) }
    }
    return result
  }
  public func read(_ path: String) async throws -> Data {
    guard let data = try Files.read(Files.resolve(path, in: folder)) else { throw ATError("\(path) is no longer in \(name).") }
    return data
  }
  public func write(_ path: String, _ data: Data) async throws {
    let url = try Files.resolve(path, in: folder)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Files.steady { try data.write(to: url, options: .atomic) }
  }
}
