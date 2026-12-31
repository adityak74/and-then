import ATCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The library in an "And Then" folder on Google Drive, through the Drive v3 REST API. With the drive.file scope it sees only its own files.
public final class DriveRemote: RemoteStore, @unchecked Sendable {
  private struct File: Decodable {
    var id: String, name: String?, mimeType: String?, parents: [String]?, sha256Checksum: String?, createdTime: String?, appProperties: [String: String]?
  }
  private struct Page: Decodable { var files: [File]; var nextPageToken: String?; var incompleteSearch: Bool? }
  private static let folderType = "application/vnd.google-apps.folder"
  private static let rootMark = ["andThen": "library"]         // finds our folder even if it is renamed or moved

  public let name = "Google Drive"
  private let auth: DriveAuth, retryDelay: TimeInterval
  private let lock = NSLock()
  private var files: [String: File]?, folders: [String: String] = [:]          // path -> file, path -> folder id; "" is the root

  public init(auth: DriveAuth) { self.auth = auth; retryDelay = 1 }
  init(auth: DriveAuth, retryDelay: TimeInterval) { self.auth = auth; self.retryDelay = retryDelay }

  public func list() async throws -> [String: String] {
    var all: [File] = [], page: String?
    repeat {
      var query = ["q": "trashed = false", "spaces": "drive", "pageSize": "1000",
                   "fields": "nextPageToken,incompleteSearch,files(id,name,mimeType,parents,sha256Checksum,createdTime,appProperties)"]
      query["pageToken"] = page
      let reply = try JSONDecoder().decode(Page.self, from: await call("GET", auth.endpoints.drive.appendingPathComponent("files"), query))
      if reply.incompleteSearch == true { throw ATError("Google Drive sent an incomplete list. Nothing was changed; try again in a moment.") }
      all += reply.files; page = reply.nextPageToken
    } while page != nil

    // Drive allows two files with one name. The oldest is the one every device agrees on.
    all.sort { ($0.createdTime ?? "", $0.id) < ($1.createdTime ?? "", $1.id) }
    let byID = Dictionary(all.map { ($0.id, $0) }) { a, _ in a }
    func path(_ f: File, _ depth: Int = 0) -> String? {
      if f.mimeType == Self.folderType, f.appProperties?["andThen"] == Self.rootMark["andThen"] { return "" }
      guard depth < 8, let n = f.name, Files.isID(n), let parent = f.parents?.first.flatMap({ byID[$0] }), let above = path(parent, depth + 1) else { return nil }
      return above.isEmpty ? n : "\(above)/\(n)"
    }
    var files: [String: File] = [:], folders: [String: String] = [:]
    for f in all {
      guard let p = path(f) else { continue }
      if f.mimeType == Self.folderType { if folders[p] == nil { folders[p] = f.id } } else if files[p] == nil { files[p] = f }
    }
    lock.withLock { self.files = files; self.folders = folders }
    return files.mapValues { $0.sha256Checksum ?? "unknown-\(UUID().uuidString)" }   // never equal, so it is read and compared
  }

  public func read(_ path: String) async throws -> Data {
    guard let file = try await known(path) else { throw ATError("\(path) is no longer in Google Drive.") }
    return try await call("GET", auth.endpoints.drive.appendingPathComponent("files/\(file.id)"), ["alt": "media"])
  }

  public func write(_ path: String, _ data: Data) async throws {
    guard path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ Files.isID(String($0)) }) else { throw ATError("Refused an unsafe file path: \(path)") }
    if let file = try await known(path) {
      do { return try await upload("PATCH", "files/\(file.id)", nil, path, data) }
      catch let e as HTTPError where e.status == 404 { _ = try await list() }     // deleted on Drive since we looked
    }
    let parts = path.split(separator: "/").map(String.init)
    let parent = try await folder(parts.dropLast().joined(separator: "/"))
    try await upload("POST", "files", ["name": parts.last!, "parents": [parent]], path, data)
  }

  private func known(_ path: String) async throws -> File? {
    if lock.withLock({ files == nil }) { _ = try await list() }
    return lock.withLock { files?[path] }
  }

  private func folder(_ path: String) async throws -> String {
    if let id = lock.withLock({ folders[path] }) { return id }
    var meta: [String: Any] = ["mimeType": Self.folderType]
    if path.isEmpty { meta["name"] = "And Then"; meta["appProperties"] = Self.rootMark } else {
      meta["name"] = (path as NSString).lastPathComponent
      meta["parents"] = [try await folder((path as NSString).deletingLastPathComponent)]
    }
    let reply = try await call("POST", auth.endpoints.drive.appendingPathComponent("files"), ["fields": "id"], JSONSerialization.data(withJSONObject: meta), "application/json; charset=UTF-8")
    let id = try JSONDecoder().decode(File.self, from: reply).id
    lock.withLock { folders[path] = id }
    return id
  }

  // MARK: Where the library is. It is found by its mark, so other devices follow when it moves.

  /// The library folder's page on drive.google.com, and the name of the folder it is in when And Then may know it.
  public func place() async throws -> (page: URL, inside: String?) {
    _ = try await list()
    let root = try await folder(""), above = try await about(root).parents?.first
    let inside: String?
    if let above { inside = try? await about(above).name } else { inside = nil }
    return (URL(string: "https://drive.google.com/drive/folders/\(root)")!, inside)
  }
  /// Lets the person choose a folder in the browser, and moves the library into it.
  public func choosePlace(account: String) async throws {
    let target = try await auth.chooseFolder(account: account)
    _ = try await list()
    let root = try await folder("")
    if target == root { return }
    guard !lock.withLock({ folders.values.contains(target) }) else { throw ATError("That folder is inside your And Then folder. Choose another one.") }
    let old = try await about(root).parents ?? []
    if old == [target] { return }
    var query = ["addParents": target, "fields": "id,parents"]
    if !old.isEmpty { query["removeParents"] = old.joined(separator: ",") }
    do { _ = try await call("PATCH", auth.endpoints.drive.appendingPathComponent("files/\(root)"), query, Data("{}".utf8), "application/json; charset=UTF-8") }
    catch let e as HTTPError where e.status == 403 || e.status == 404 { throw ATError("Google did not let And Then use that folder. Choose one you own.") }
  }
  private func about(_ id: String) async throws -> File {
    try JSONDecoder().decode(File.self, from: await call("GET", auth.endpoints.drive.appendingPathComponent("files/\(id)"), ["fields": "id,name,parents"]))
  }

  // MARK: Uploads. https://developers.google.com/workspace/drive/api/guides/manage-uploads

  private func upload(_ method: String, _ target: String, _ meta: [String: Any]?, _ path: String, _ data: Data) async throws {
    let url = auth.endpoints.upload.appendingPathComponent(target), json = "application/json; charset=UTF-8"
    let fields = "id,name,mimeType,parents,sha256Checksum,createdTime"
    let type = ["md": "text/markdown", "fountain": "text/plain", "json": "application/json", "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg",
                "webp": "image/webp", "gif": "image/gif", "heic": "image/heic", "tiff": "image/tiff", "svg": "image/svg+xml", "m4a": "audio/mp4"][(path as NSString).pathExtension.lowercased()] ?? "application/octet-stream"
    let metaData = try JSONSerialization.data(withJSONObject: meta ?? [:])
    let reply: Data
    if data.count > 5_000_000 {
      let start = try await request(method, url, ["uploadType": "resumable", "fields": fields], metaData, json, ["X-Upload-Content-Type": type, "X-Upload-Content-Length": "\(data.count)"])
      guard let place = start.1.value(forHTTPHeaderField: "Location").flatMap({ URL(string: $0) }), place.scheme == url.scheme, place.host == url.host else {
        throw ATError("Google Drive did not accept a large file. Try again later.")
      }
      reply = try await call("PUT", place, [:], data, type)
    } else if meta == nil {
      reply = try await call(method, url, ["uploadType": "media", "fields": fields], data, type)
    } else {
      let mark = "and-then-\(UUID().uuidString)"
      var body = Data("--\(mark)\r\nContent-Type: \(json)\r\n\r\n".utf8)
      body += metaData + Data("\r\n--\(mark)\r\nContent-Type: \(type)\r\n\r\n".utf8) + data + Data("\r\n--\(mark)--\r\n".utf8)
      reply = try await call(method, url, ["uploadType": "multipart", "fields": fields], body, "multipart/related; boundary=\(mark)")
    }
    let file = try JSONDecoder().decode(File.self, from: reply)
    if let sum = file.sha256Checksum, sum != Files.hash(data) { throw ATError("\(path) did not arrive on Google Drive intact. It will be sent again.") }
    lock.withLock { files?[path] = file }
  }

  // MARK: Requests

  struct HTTPError: LocalizedError {
    var status: Int, reason: String
    var errorDescription: String? {
      switch reason {
      case "storageQuotaExceeded": return "Your Google Drive is full. Free some space to keep syncing."
      case "accessNotConfigured": return "The Google Drive API is not turned on for And Then's key. If the key is your own, turn it on in the Google Cloud console."
      default: return status == 401 ? "Google Drive did not accept the sign-in. Sign in again." : "Google Drive answered with an error (\(status)\(reason.isEmpty ? "" : ", \(reason)")). Try again later."
      }
    }
  }
  private struct Failure: Decodable {
    struct Body: Decodable { struct Item: Decodable { var reason: String? }; var errors: [Item]? }
    var error: Body
  }

  private func call(_ method: String, _ url: URL, _ query: [String: String] = [:], _ body: Data? = nil, _ type: String? = nil) async throws -> Data {
    try await request(method, url, query, body, type).0
  }
  /// Backs off and retries when Google is busy, and renews the access token once if it is refused.
  private func request(_ method: String, _ url: URL, _ query: [String: String], _ body: Data? = nil, _ type: String? = nil, _ headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
    var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
    if !query.isEmpty { parts.queryItems = (parts.queryItems ?? []) + query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
    var r = URLRequest(url: parts.url!)
    r.httpMethod = method; r.httpBody = body
    r.setValue(type, forHTTPHeaderField: "Content-Type")
    for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
    var attempt = 0, rejected: String?
    while true {
      let token = try await auth.accessToken(rejected: rejected)
      r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
      let (data, response) = try await auth.session.data(for: r)
      guard let http = response as? HTTPURLResponse else { throw ATError("Google Drive sent an answer And Then could not read.") }
      if (200..<300).contains(http.statusCode) { return (data, http) }
      let error = HTTPError(status: http.statusCode, reason: (try? JSONDecoder().decode(Failure.self, from: data))?.error.errors?.first?.reason ?? "")
      if error.status == 401, rejected == nil { rejected = token; continue }
      let busy = error.status == 429 || error.status >= 500 || ["rateLimitExceeded", "userRateLimitExceeded"].contains(error.reason)
      guard busy, attempt < 4 else { throw error }
      try await Task.sleep(nanoseconds: UInt64(retryDelay * (pow(2, Double(attempt)) + .random(in: 0...1)) * 1_000_000_000))
      attempt += 1
    }
  }
}
