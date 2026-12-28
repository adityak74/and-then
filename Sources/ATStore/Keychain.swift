import ATCore
import Foundation
import Security

/// Small secrets in the login keychain, one per account name.
public struct Keychain: Sendable {
  public let service: String
  public init(service: String = "And Then") { self.service = service }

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
}
