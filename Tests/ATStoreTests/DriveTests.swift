import ATCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import ATStore

/// Enough of Google to test against: sign-in, tokens, and the parts of Drive v3 that DriveRemote uses.
final class FakeGoogle: @unchecked Sendable {
  struct File { var id: String, name: String, parents: [String], type: String, data: Data, created: String, props: [String: String] }
  let host = "fake-\(UUID().uuidString.lowercased()).test", lock = NSLock()
  var files: [File] = [], requests: [String] = [], challenge = "", redirect = "", tokens = 0, validToken = "", refresh = "refresh-1", grantedScope = DriveAuth.scope
  var failures: [(status: Int, reason: String)] = [], refuseRefresh = false, revoked: [String] = [], pageSize = 1000, pending: (String, String, [String: Any])?, ids = 0, email = "mara@example.com"

  static let registry = NSLock()
  static var all: [String: FakeGoogle] = [:]
  init() { Self.registry.withLock { Self.all[host] = self } }
  var session: URLSession { let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [Wire.self]; return URLSession(configuration: c) }
  var endpoints: GoogleEndpoints {
    var e = GoogleEndpoints(); let base = URL(string: "https://\(host)")!
    e.authorize = base.appendingPathComponent("auth"); e.token = base.appendingPathComponent("token"); e.revoke = base.appendingPathComponent("revoke")
    e.drive = base.appendingPathComponent("drive/v3"); e.upload = base.appendingPathComponent("upload/drive/v3")
    return e
  }

  final class Wire: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host?.hasPrefix("fake-") == true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
      var body = request.httpBody ?? Data()
      if let s = request.httpBodyStream {
        s.open(); var b = [UInt8](repeating: 0, count: 65_536)
        while case let n = s.read(&b, maxLength: b.count), n > 0 { body.append(contentsOf: b[..<n]) }
      }
      let google = FakeGoogle.registry.withLock { FakeGoogle.all[request.url!.host!]! }
      let (status, data, headers) = google.lock.withLock { google.answer(request, body) }
      client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
    }
  }

  static func query(_ s: String) -> [String: String] {
    var c = URLComponents(); c.percentEncodedQuery = s
    return Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
  }
  private func json(_ o: Any, _ status: Int = 200) -> (Int, Data, [String: String]) { (status, try! JSONSerialization.data(withJSONObject: o), ["Content-Type": "application/json"]) }
  private func show(_ f: File) -> [String: Any] {
    var o: [String: Any] = ["id": f.id, "name": f.name, "mimeType": f.type, "parents": f.parents, "createdTime": f.created, "appProperties": f.props]
    if !f.type.hasSuffix(".folder") { o["sha256Checksum"] = Files.hash(f.data) }
    return o
  }
  func add(_ name: String, _ parents: [String], _ type: String = "text/plain", _ data: Data = Data(), _ props: [String: String] = [:]) -> File {
    ids += 1
    let f = File(id: "id\(ids)", name: name, parents: parents, type: type, data: data, created: String(format: "2026-01-01T00:00:%02dZ", ids % 60), props: props)
    files.append(f); return f
  }

  private func answer(_ r: URLRequest, _ body: Data) -> (Int, Data, [String: String]) {
    let url = r.url!, q = Self.query(url.query(percentEncoded: true) ?? ""), method = r.httpMethod!
    requests.append("\(method) \(url.path)\(q["uploadType"].map { " \($0)" } ?? "")")
    let isForm = r.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded"
    let form = Self.query(String(decoding: isForm ? body : Data(), as: UTF8.self))
    if url.path == "/token" {
      if form["client_id"] != "client" || form["client_secret"] != "secret" { return json(["error": "invalid_client"], 401) }
      if form["grant_type"] == "authorization_code" {
        guard form["code"] == "the+code/=", form["redirect_uri"] == redirect, DriveAuth.challenge(form["code_verifier"] ?? "") == challenge else { return json(["error": "invalid_grant"], 400) }
      } else if refuseRefresh || form["refresh_token"] != refresh { return json(["error": "invalid_grant", "error_description": "secret detail"], 400) }
      tokens += 1; validToken = "access-\(tokens)"
      var o: [String: Any] = ["access_token": validToken, "expires_in": 3600, "scope": grantedScope, "token_type": "Bearer"]
      if form["grant_type"] == "authorization_code" { o["refresh_token"] = refresh }
      return json(o)
    }
    if url.path == "/revoke" { revoked.append(form["token"] ?? ""); return json([:]) }
    guard r.value(forHTTPHeaderField: "Authorization") == "Bearer \(validToken)" else { return json(["error": ["errors": [["reason": "authError"]]]], 401) }
    if !failures.isEmpty { let f = failures.removeFirst(); return json(["error": ["errors": [["reason": f.reason]]]], f.status) }
    let last = url.lastPathComponent, isUpload = url.path.hasPrefix("/upload/")
    if method == "PUT", let p = pending { pending = nil; return store(p.0, p.1, p.2, body) }
    if isUpload {
      let type = r.value(forHTTPHeaderField: "Content-Type") ?? ""
      switch q["uploadType"] {
      case "media": return store(method, last, [:], body)
      case "multipart":
        guard body.count <= 5_242_880 else { return json([:], 413) }
        let mark = Data("--\(type.components(separatedBy: "boundary=")[1])".utf8), gap = Data("\r\n\r\n".utf8)
        let a = body.range(of: mark)!, b = body.range(of: mark, in: a.upperBound..<body.endIndex)!, c = body.range(of: mark, in: b.upperBound..<body.endIndex)!
        let meta = body[body.range(of: gap, in: a.upperBound..<b.lowerBound)!.upperBound..<(b.lowerBound - 2)]
        let data = body[body.range(of: gap, in: b.upperBound..<c.lowerBound)!.upperBound..<(c.lowerBound - 2)]
        return store(method, last, try! JSONSerialization.jsonObject(with: Data(meta)) as! [String: Any], Data(data))
      default:
        pending = (method, last, try! JSONSerialization.jsonObject(with: body) as! [String: Any])
        return (200, Data(), ["Location": "https://\(host)/upload/drive/v3/files?upload_id=1"])
      }
    }
    if last == "about" { return json(["user": ["emailAddress": email]]) }
    if method == "PATCH", let i = files.firstIndex(where: { $0.id == last }) {
      let gone = (q["removeParents"] ?? "").split(separator: ",").map(String.init)
      files[i].parents = files[i].parents.filter { !gone.contains($0) } + [q["addParents"]!]
      return json(show(files[i]))
    }
    if method == "GET", q["alt"] == nil, let f = files.first(where: { $0.id == last }) { return json(show(f)) }
    if method == "POST" {
      let m = try! JSONSerialization.jsonObject(with: body) as! [String: Any]
      return json(show(add(m["name"] as! String, m["parents"] as? [String] ?? [], m["mimeType"] as! String, Data(), m["appProperties"] as? [String: String] ?? [:])))
    }
    if last == "files" {
      let from = Int(q["pageToken"] ?? "0")!, page = files.dropFirst(from).prefix(pageSize)
      var o: [String: Any] = ["files": page.map(show)]
      if from + pageSize < files.count { o["nextPageToken"] = "\(from + pageSize)" }
      return json(o)
    }
    return files.first { $0.id == last }.map { (200, $0.data, [:]) } ?? json(["error": ["errors": [["reason": "notFound"]]]], 404)
  }
  private func store(_ method: String, _ id: String, _ meta: [String: Any], _ data: Data) -> (Int, Data, [String: String]) {
    if method == "POST" { return json(show(add(meta["name"] as! String, meta["parents"] as! [String], "x", data))) }
    guard let i = files.firstIndex(where: { $0.id == id }) else { return json(["error": ["errors": [["reason": "notFound"]]]], 404) }
    files[i].data = data
    return json(show(files[i]))
  }
}

@Suite struct DriveTests {
  let google = FakeGoogle(), keychain = Keychain(service: "And Then TEST \(UUID().uuidString)")

  /// The time limit is only there so that a mistake ends the test; a busy build machine can need most of a minute.
  /// `browser` gets the redirect address and state, and plays the part of the person and Google's page.
  func auth(timeout: TimeInterval = 60, browser: @escaping @Sendable (String, String) async -> Void = { redirect, state in
    _ = try? await URLSession.shared.data(from: URL(string: "\(redirect)/?state=\(state)&code=the%2Bcode%2F%3D")!)
  }) -> DriveAuth {
    let google = google
    return DriveAuth(clientID: "client", clientSecret: "secret", openURL: { url in
      let q = FakeGoogle.query(url.query(percentEncoded: true)!)
      google.lock.withLock { google.challenge = q["code_challenge"]!; google.redirect = q["redirect_uri"]!; google.requests.append(url.absoluteString) }
      Task { await browser(q["redirect_uri"]!, q["state"]!) }
    }, session: google.session, endpoints: google.endpoints, keychain: keychain, timeout: timeout)
  }

  @Test func signInAndOut() async throws {
    defer { try? keychain.delete("client") }
    let a = auth()
    #expect(!a.isSignedIn)
    try await a.signIn()
    #expect(a.isSignedIn)
    #expect(try keychain.get("client") == "refresh-1")
    let q = FakeGoogle.query(URL(string: google.requests[0])!.query(percentEncoded: true)!)
    #expect(q["code_challenge_method"] == "S256" && q["response_type"] == "code" && q["scope"] == "https://www.googleapis.com/auth/drive.file")
    #expect(q["redirect_uri"]!.hasPrefix("http://127.0.0.1:") && q["state"]!.count == 43)
    #expect(auth().isSignedIn)                                                // a later launch
    a.signOut()
    #expect(!a.isSignedIn)
    #expect(try keychain.get("client") == nil)
    for _ in 0..<100 where google.lock.withLock({ google.revoked.isEmpty }) { try await Task.sleep(nanoseconds: 20_000_000) }
    #expect(google.lock.withLock { google.revoked } == ["refresh-1"])
  }

  /// The browser of someone who picks `folder` in Google's chooser.
  func picking(_ folder: String?) -> DriveAuth {
    auth { r, s in _ = try? await URLSession.shared.data(from: URL(string: "\(r)/?state=\(s)&code=the%2Bcode%2F%3D\(folder.map { "&picked_file_ids=\($0)" } ?? "")")!) }
  }
  @Test func theLibraryMovesToAChosenFolder() async throws {
    defer { try? keychain.delete("client") }
    let folder = "application/vnd.google-apps.folder", novels = google.add("Novels", ["top"], folder)
    let a = picking(novels.id), r = DriveRemote(auth: a, retryDelay: 0.001)
    try await a.signIn()
    #expect(try await a.account() == "mara@example.com")
    try await r.write("p1/draft.md", Data("one".utf8))
    #expect(try await r.place().inside == nil)
    try await r.choosePlace(account: "Mara@example.com")
    let q = FakeGoogle.query(URL(string: google.requests.last { $0.hasPrefix("https") }!)!.query(percentEncoded: true)!)
    #expect(q["trigger_onepick"] == "true" && q["allow_folder_selection"] == "true" && q["prompt"] == "consent" && q["scope"] == DriveAuth.scope && q["login_hint"] == "Mara@example.com")
    let root = try #require(google.files.first { $0.name == "And Then" })
    #expect(root.parents == [novels.id] && google.files.filter { $0.name == "And Then" }.count == 1)
    let place = try await r.place()
    #expect(place.inside == "Novels" && place.page.lastPathComponent == root.id)
    #expect(try await DriveRemote(auth: auth(), retryDelay: 0.001).list() == ["p1/draft.md": Files.hash(Data("one".utf8))])      // another device follows
    try await r.choosePlace(account: "mara@example.com")                       // the same place again
    #expect(google.requests.filter { $0.hasPrefix("PATCH /drive") }.count == 1)
  }
  @Test func foldersThatCannotBeChosen() async throws {
    defer { try? keychain.delete("client") }
    let a = picking(nil), r = DriveRemote(auth: a, retryDelay: 0.001)
    try await a.signIn(); try await r.write("p1/draft.md", Data("one".utf8))
    await #expect(throws: ATError("No folder was chosen.")) { try await r.choosePlace(account: "mara@example.com") }
    let inside = google.files.first { $0.name == "p1" }!.id
    await #expect { try await DriveRemote(auth: picking(inside), retryDelay: 0.001).choosePlace(account: "mara@example.com") } throws: { $0.localizedDescription.contains("inside your And Then folder") }
    google.email = "other@example.com"; google.refresh = "refresh-other"
    await #expect { try await DriveRemote(auth: picking("x"), retryDelay: 0.001).choosePlace(account: "mara@example.com") } throws: { $0.localizedDescription.contains("other@example.com") }
    #expect(try keychain.get("client") == "refresh-1")                         // still the first account
    #expect(google.files.first { $0.name == "And Then" }?.parents == [])
  }

  @Test func strangersCannotFinishTheSignIn() async throws {
    defer { try? keychain.delete("client") }
    let seen = Clock2()
    let a = auth { redirect, state in
      for bad in ["/?state=wrong&code=evil", "/?code=evil", "/favicon.ico"] {
        let r = try? await URLSession.shared.data(from: URL(string: redirect + bad)!).1 as? HTTPURLResponse
        seen.statuses.append(r?.statusCode ?? 0)
      }
      _ = try? await URLSession.shared.data(from: URL(string: "\(redirect)/?state=\(state)&code=the%2Bcode%2F%3D")!)
    }
    try await a.signIn()
    #expect(seen.statuses == [404, 404, 404] && a.isSignedIn)
  }
  final class Clock2: @unchecked Sendable { var statuses: [Int] = [] }

  @Test func signInThatDoesNotWork() async throws {
    defer { try? keychain.delete("client") }
    let declined = auth { r, s in _ = try? await URLSession.shared.data(from: URL(string: "\(r)/?state=\(s)&error=access_denied")!) }
    await #expect(throws: ATError("Google Drive was not connected, because access was declined.")) { try await declined.signIn() }
    await #expect(throws: ATError.self) { try await auth(timeout: 0.3) { _, _ in }.signIn() }
    let waiting = auth { _, _ in }, task = Task { try await waiting.signIn() }
    try await Task.sleep(nanoseconds: 100_000_000); task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    google.grantedScope = "openid"
    await #expect(throws: ATError.self) { try await auth().signIn() }
    #expect(try keychain.get("client") == nil)
    // RFC 7636, appendix B
    #expect(DriveAuth.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
  }

  @Test func filesRoundTrip() async throws {
    defer { try? keychain.delete("client") }
    try keychain.set("refresh-1", for: "client")
    google.pageSize = 2
    let r = DriveRemote(auth: auth(), retryDelay: 0.001)
    #expect(try await r.list().isEmpty)
    let text = Data("kettle 🫖\r\n--x".utf8), big = Data((0..<6_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    try await r.write("p1/draft.md", text)
    try await r.write("p1/panels/art.png", big)
    try await r.write("p1/draft.md", text + text)
    #expect(google.requests.contains("PATCH /upload/drive/v3/files/id3 media") && google.requests.contains("POST /upload/drive/v3/files resumable"))
    #expect(google.files.filter { $0.name == "And Then" }.count == 1 && google.files.count == 5)
    let fresh = DriveRemote(auth: auth(), retryDelay: 0.001)                 // another device
    #expect(try await fresh.list() == ["p1/draft.md": Files.hash(text + text), "p1/panels/art.png": Files.hash(big)])
    #expect(try await fresh.read("p1/draft.md") == text + text)
    #expect(try await fresh.read("p1/panels/art.png") == big)
    // Removed on Drive after we looked: made again. Unsafe paths are refused.
    google.files.removeAll { $0.name == "draft.md" }
    try await fresh.write("p1/draft.md", text)
    #expect(google.files.filter { $0.name == "draft.md" }.count == 1)
    await #expect(throws: ATError.self) { try await fresh.write("../x", text) }
    await #expect(throws: ATError.self) { try await fresh.read("nope/draft.md") }
  }

  @Test func oddThingsInDrive() async throws {
    defer { try? keychain.delete("client") }
    try keychain.set("refresh-1", for: "client")
    let folder = "application/vnd.google-apps.folder"
    let root = google.add("Renamed by the person", ["elsewhere"], folder, Data(), ["andThen": "library"]), p = google.add("p1", [root.id], folder)
    _ = google.add("draft.md", [p.id], "x", Data("older".utf8)); _ = google.add("draft.md", [p.id], "x", Data("newer".utf8))
    _ = google.add("../../evil.md", [p.id]); _ = google.add("loose.md", ["elsewhere"])
    google.files.append(.init(id: "loop", name: "loop", parents: ["loop"], type: folder, data: Data(), created: "", props: [:]))
    let r = DriveRemote(auth: auth(), retryDelay: 0.001)
    #expect(try await r.list() == ["p1/draft.md": Files.hash(Data("older".utf8))])
  }

  @Test func busyExpiredAndEnded() async throws {
    defer { try? keychain.delete("client") }
    try keychain.set("refresh-1", for: "client")
    let a = auth(), r = DriveRemote(auth: a, retryDelay: 0.001)
    google.failures = [(429, ""), (503, ""), (403, "userRateLimitExceeded")]
    _ = try await r.list()
    google.validToken = "revoked early"                                       // 401, then a new token
    _ = try await r.list()
    #expect(google.tokens == 2)
    google.failures = [(403, "storageQuotaExceeded")]
    await #expect { try await r.list() } throws: { $0.localizedDescription.contains("full") }
    google.refuseRefresh = true; google.validToken = ""
    await #expect { try await r.list() } throws: { $0.localizedDescription.contains("Sign in again") && !$0.localizedDescription.contains("detail") }
    #expect(!a.isSignedIn)
    #expect(try keychain.get("client") == nil)
  }

  @Test func wholeSyncThroughDrive() async throws {
    defer { try? keychain.delete("client") }
    try keychain.set("refresh-1", for: "client")
    let temp = Temp(), stores = ["A", "B"].map { DiskStore(library: temp["\($0)/Library"]) }
    let engines = ["A", "B"].map { SyncEngine(library: temp["\($0)/Library"], remote: DriveRemote(auth: auth(), retryDelay: 0.001), stateFile: temp["\($0)/sync.json"]) }
    let p = try stores[0].create(title: "やかん", kind: .story, text: "one")
    _ = try await engines[0].sync(); _ = try await engines[1].sync()
    try stores[0].saveText("from A", for: p.id); try stores[1].saveText("from B", for: p.id)
    _ = try await engines[0].sync()
    #expect(try await engines[1].sync().conflicts.count == 1)
    _ = try await engines[0].sync()
    for s in stores { #expect(try Set(s.projects().map { try s.text(of: $0.id) }) == ["from A", "from B"]) }
    #expect(google.files.contains { $0.name == "やかん.md" })
    // The token is nowhere on disk
    for f in FileManager.default.subpaths(atPath: temp.url.path)! { #expect(get(temp[f])?.contains("refresh-1") != true) }
  }
}
