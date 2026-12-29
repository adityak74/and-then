import ATCore
#if os(Windows)
import CWin
#else
import CryptoKit
#endif
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where Google lives. Tests point this at a fake.
public struct GoogleEndpoints: Sendable {
  public var authorize = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
  public var token = URL(string: "https://oauth2.googleapis.com/token")!
  public var revoke = URL(string: "https://oauth2.googleapis.com/revoke")!
  public var drive = URL(string: "https://www.googleapis.com/drive/v3")!
  public var upload = URL(string: "https://www.googleapis.com/upload/drive/v3")!
  public init() {}
}

/// Google sign-in for installed apps: the browser, a one-time address on 127.0.0.1, PKCE, and access only to files And Then makes.
/// https://developers.google.com/identity/protocols/oauth2/native-app
public final class DriveAuth: @unchecked Sendable {
  static let scope = "https://www.googleapis.com/auth/drive.file"
  let session: URLSession, endpoints: GoogleEndpoints
  private let clientID: String, clientSecret: String, openURL: @Sendable (URL) -> Void, keychain: Keychain, timeout: TimeInterval
  private let lock = NSLock()
  private var access: (token: String, expires: Date)?          // memory only
  private var signedIn: Bool?

  /// The refresh token is kept in `keychain` under the client id, and nowhere else. The default session caches nothing on disk.
  public init(clientID: String, clientSecret: String, openURL: @escaping @Sendable (URL) -> Void, session: URLSession = URLSession(configuration: .ephemeral),
              endpoints: GoogleEndpoints = GoogleEndpoints(), keychain: Keychain = Keychain(service: "And Then Google Drive"), timeout: TimeInterval = 300) {
    self.clientID = clientID; self.clientSecret = clientSecret; self.openURL = openURL
    self.session = session; self.endpoints = endpoints; self.keychain = keychain; self.timeout = timeout
  }

  public var isSignedIn: Bool {
    lock.withLock {
      if let signedIn { return signedIn }
      let found = ((try? keychain.get(clientID)) ?? nil) != nil
      signedIn = found
      return found
    }
  }

  public func signIn() async throws {
    let (reply, _) = try await consent([:])
    try keep(reply)
  }

  /// Opens Google's own folder chooser in the browser and returns the folder's id. `account` is the address already connected:
  /// choosing with another one changes nothing here, so the library cannot end up in two accounts.
  /// https://developers.google.com/workspace/drive/picker/guides/desktop-mobile-picker
  func chooseFolder(account: String) async throws -> String {
    let (reply, answer) = try await consent(["trigger_onepick": "true", "allow_folder_selection": "true", "mimetypes": "application/vnd.google-apps.folder", "login_hint": account])
    guard let id = answer["picked_file_ids"]?.split(separator: ",").first.map(String.init), !id.isEmpty else { throw ATError("No folder was chosen.") }
    let who = try await Self.account(reply.access_token, session, endpoints)
    guard who.lowercased() == account.lowercased() else { throw ATError("That folder belongs to \(who), but And Then is connected to \(account). Choose a folder in that account.") }
    try keep(reply)
    return id
  }
  /// The address of the Google account a token belongs to.
  private static func account(_ token: String, _ session: URLSession, _ endpoints: GoogleEndpoints) async throws -> String {
    struct About: Decodable { struct User: Decodable { var emailAddress: String }; var user: User }
    var r = URLRequest(url: endpoints.drive.appendingPathComponent("about").appending(queryItems: [URLQueryItem(name: "fields", value: "user(emailAddress)")]))
    r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    guard let a = try? JSONDecoder().decode(About.self, from: try await session.data(for: r).0) else { throw ATError("Google did not say whose Drive this is. Try again.") }
    return a.user.emailAddress
  }
  public func account() async throws -> String { try await Self.account(try await accessToken(), session, endpoints) }

  private func keep(_ reply: Reply) throws {
    guard let refresh = reply.refresh_token else { throw ATError("Google did not send a lasting sign-in. Remove And Then from your Google account's connections, then sign in again.") }
    try keychain.set(refresh, for: clientID)
    remember(reply, signedIn: true)
  }
  private func consent(_ extra: [String: String]) async throws -> (Reply, [String: String]) {
    guard !clientID.isEmpty else { throw ATError("Add your Google client ID in Settings first.") }
    let verifier = try Self.random(), state = try Self.random()
    let listener = try Loopback()
    var url = URLComponents(url: endpoints.authorize, resolvingAgainstBaseURL: false)!
    url.queryItems = extra.merging(["client_id": clientID, "redirect_uri": listener.address, "response_type": "code", "scope": Self.scope, "state": state,
                      "code_challenge": Self.challenge(verifier), "code_challenge_method": "S256", "access_type": "offline", "prompt": "consent"]) { _, b in b }
      .sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    openURL(url.url!)
    let answer = try await listener.answer(state: state, timeout: timeout)
    let reply = try await token(["grant_type": "authorization_code", "code": answer["code"] ?? "", "code_verifier": verifier, "redirect_uri": listener.address])
    guard reply.scope?.split(separator: " ").contains(Substring(Self.scope)) ?? true else {
      throw ATError("Google did not give access to Drive files. Sign in again and leave the Drive box ticked.")
    }
    return (reply, answer)
  }

  /// Forgets the sign-in here at once, and asks Google to cancel it too.
  public func signOut() {
    let refresh = (try? keychain.get(clientID)) ?? nil
    forget()
    guard let refresh else { return }
    let request = Self.form(endpoints.revoke, ["token": refresh]), session = session
    Task { _ = try? await session.data(for: request) }
  }

  private func forget() {
    try? keychain.delete(clientID)
    lock.withLock { access = nil; signedIn = false }
  }
  private func remember(_ reply: Reply, signedIn now: Bool) {
    lock.withLock { access = (reply.access_token, Date().addingTimeInterval(TimeInterval(reply.expires_in ?? 3600) - 60)); signedIn = now }
  }

  /// A current access token. `rejected` is one Google has just refused.
  func accessToken(rejected: String? = nil) async throws -> String {
    if let a = lock.withLock({ access }), a.token != rejected, a.expires > Date() { return a.token }
    guard let refresh = try keychain.get(clientID) else { throw ATError("Sign in to Google Drive to sync.") }
    let reply = try await token(["grant_type": "refresh_token", "refresh_token": refresh])
    if let new = reply.refresh_token { try keychain.set(new, for: clientID) }
    remember(reply, signedIn: true)
    return reply.access_token
  }

  private struct Reply: Decodable { var access_token: String, expires_in: Int?, refresh_token: String?, scope: String? }
  private struct Failure: Decodable { var error: String }
  private func token(_ fields: [String: String]) async throws -> Reply {
    var fields = fields
    fields["client_id"] = clientID
    if !clientSecret.isEmpty { fields["client_secret"] = clientSecret }
    let (data, response) = try await session.data(for: Self.form(endpoints.token, fields))
    if (response as? HTTPURLResponse)?.statusCode == 200, let reply = try? JSONDecoder().decode(Reply.self, from: data) { return reply }
    // Only Google's error code is repeated; the reply itself could hold a token.
    let error = (try? JSONDecoder().decode(Failure.self, from: data))?.error ?? "no reason given"
    if error == "invalid_grant", fields["grant_type"] == "refresh_token" { forget(); throw ATError("Your Google Drive sign-in has ended. Sign in again to keep syncing.") }
    throw ATError("Google did not accept the sign-in (\(error)).")
  }

  private static func form(_ url: URL, _ fields: [String: String]) -> URLRequest {
    let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    var r = URLRequest(url: url)
    r.httpMethod = "POST"
    r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    r.httpBody = Data(fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: safe)!)" }.joined(separator: "&").utf8)
    return r
  }
  private static func random() throws -> String {
    #if os(Windows)
    guard let bytes = Win.random(32) else { throw ATError("Could not start a secure sign-in.") }
    #else
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw ATError("Could not start a secure sign-in.") }
    #endif
    return base64URL(Data(bytes))
  }
  static func challenge(_ verifier: String) -> String { base64URL(Data(Files.sha256(Data(verifier.utf8)))) }
  private static func base64URL(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }
}

/// Listens on 127.0.0.1 at a port the system picks, until the browser comes back with our `state`. Anything else is turned away.
private final class Loopback: @unchecked Sendable {
  let address: String
  private let fd: Int32
  private let lock = NSLock()
  private var cancelled = false

  #if os(Windows)
  init() throws {
    var port: UInt16 = 0
    fd = cw_listen_loopback(&port)
    address = "http://127.0.0.1:\(port)"
    if fd < 0 { throw ATError("Could not open a local address for the Google sign-in.") }
  }
  deinit { cw_close(fd) }
  /// The next browser to call, waiting a fifth of a second at most.
  private func next() -> Int32? {
    let client = cw_accept(fd, 200)
    guard client >= 0 else { return nil }
    cw_timeout(client, 1, 1)
    return client
  }
  private static func close(_ s: Int32) { cw_close(s) }
  private static func recv(_ s: Int32, _ b: inout [UInt8]) -> Int { Int(cw_read(s, &b, Int32(b.count))) }
  private static func send(_ s: Int32, _ b: [UInt8]) { _ = cw_write(s, b, Int32(b.count)) }
  #else
  init() throws {
    fd = socket(AF_INET, SOCK_STREAM, 0)
    var a = sockaddr_in()
    a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
    var size = socklen_t(MemoryLayout<sockaddr_in>.size)
    let fd = fd
    let ok = withUnsafeMutablePointer(to: &a) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { fd >= 0 && bind(fd, $0, size) == 0 && listen(fd, 8) == 0 && getsockname(fd, $0, &size) == 0 }
    }
    address = "http://127.0.0.1:\(UInt16(bigEndian: a.sin_port))"
    if !ok { if fd >= 0 { Darwin.close(fd) }; throw ATError("Could not open a local address for the Google sign-in.") }
  }
  deinit { Darwin.close(fd) }
  /// The next browser to call, waiting a fifth of a second at most.
  private func next() -> Int32? {
    var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    guard poll(&p, 1, 200) > 0 else { return nil }
    let client = accept(fd, nil, nil)
    guard client >= 0 else { return nil }
    var on: Int32 = 1, patience = timeval(tv_sec: 1, tv_usec: 0)
    setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
    return client
  }
  private static func close(_ s: Int32) { Darwin.close(s) }
  private static func recv(_ s: Int32, _ b: inout [UInt8]) -> Int { Darwin.recv(s, &b, b.count, 0) }
  private static func send(_ s: Int32, _ b: [UInt8]) { _ = Darwin.send(s, b, b.count, 0) }
  #endif

  /// What Google sent back: the code, and the folder if one was asked for.
  func answer(state: String, timeout: TimeInterval) async throws -> [String: String] {
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { done in
        DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result { try self.wait(state, Date().addingTimeInterval(timeout)) }) }
      }
    } onCancel: { lock.withLock { cancelled = true } }
  }

  private func wait(_ state: String, _ deadline: Date) throws -> [String: String] {
    while Date() < deadline {
      if lock.withLock({ cancelled }) { throw CancellationError() }
      guard let client = next() else { continue }
      defer { Self.close(client) }
      var request = Data(), buffer = [UInt8](repeating: 0, count: 4096)
      while request.count < 16_384, request.range(of: Data("\r\n".utf8)) == nil {
        let n = Self.recv(client, &buffer)
        if n <= 0 { break }
        request.append(contentsOf: buffer[..<n])
      }
      let line = String(decoding: request, as: UTF8.self).prefix { $0 != "\r\n" && $0 != "\n" }.split(separator: " ")
      var query: [String: String] = [:]
      if line.count == 3, line[0] == "GET", line[1].hasPrefix("/") {
        for item in URLComponents(string: address + line[1])?.queryItems ?? [] { query[item.name] = item.value }
      }
      guard query["state"] == state, query["code"] != nil || query["error"] != nil else { reply(client, "404 Not Found", "This page is only for signing in."); continue }
      if query["code"] != nil { reply(client, "200 OK", "All done. You can close this page and go back to And Then."); return query }
      reply(client, "200 OK", "Nothing was connected. You can close this page.")
      throw ATError(query["error"] == "access_denied" ? "Google Drive was not connected, because access was declined." : "Google could not finish the sign-in. Try again.")
    }
    throw ATError("The Google sign-in was not finished in time. Try again.")
  }
  private func reply(_ client: Int32, _ status: String, _ text: String) {
    let body = "<!doctype html><meta charset=utf-8><title>And Then</title><body style=\"font:20px Charter,Georgia,serif;margin:20vh auto;max-width:30em\">\(text)"
    let bytes = Array("HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)".utf8)
    Self.send(client, bytes)
  }
}
