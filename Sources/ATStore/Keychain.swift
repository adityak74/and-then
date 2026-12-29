import ATCore
import Foundation
#if os(Windows)
import CWin
#else
import Security
#endif

/// Small secrets in the login keychain (Credential Manager on Windows), one per account name.
public struct Keychain: Sendable {
  public let service: String
  public init(service: String = "And Then") { self.service = service }

  #if os(Windows)
  private func target(_ account: String) -> String { "\(service):\(account)" }
  public func get(_ account: String) throws -> String? {
    var out = [UInt8](repeating: 0, count: 5 * 512)              // the most Credential Manager holds
    let n = Win.wide(target(account)) { cw_secret_read($0, &out, Int32(out.count)) }
    if n == -1 { return nil }
    guard n >= 0 else { throw ATError("Windows Credential Manager said: \(Win.lastError())") }
    return String(decoding: out[..<Int(n)], as: UTF8.self)
  }
  public func set(_ value: String, for account: String) throws {
    let bytes = Array(value.utf8)
    guard Win.wide(target(account), { t in Win.wide(account) { cw_secret_write(t, $0, bytes, Int32(bytes.count)) } }) != 0 else { throw ATError("Windows Credential Manager said: \(Win.lastError())") }
  }
  public func delete(_ account: String) throws {
    guard Win.wide(target(account), cw_secret_delete) != 0 else { throw ATError("Windows Credential Manager said: \(Win.lastError())") }
  }
  #else
  private func query(_ account: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
  }
  public func get(_ account: String) throws -> String? {
    var q = query(account), out: CFTypeRef?
    q[kSecReturnData as String] = true
    let status = SecItemCopyMatching(q as CFDictionary, &out)
    if status == errSecItemNotFound { return nil }
    try check(status)
    return (out as? Data).map { String(decoding: $0, as: UTF8.self) }
  }
  public func set(_ value: String, for account: String) throws {
    let data = [kSecValueData as String: Data(value.utf8)]
    let status = SecItemUpdate(query(account) as CFDictionary, data as CFDictionary)
    if status != errSecItemNotFound { return try check(status) }
    try check(SecItemAdd(query(account).merging(data) { $1 } as CFDictionary, nil))
  }
  public func delete(_ account: String) throws {
    let status = SecItemDelete(query(account) as CFDictionary)
    if status != errSecItemNotFound { try check(status) }
  }
  private func check(_ status: OSStatus) throws {
    guard status != errSecSuccess else { return }
    throw ATError("The keychain said: \(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")")
  }
  #endif
}
