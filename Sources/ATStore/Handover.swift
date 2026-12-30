#if os(macOS)      // Credential Manager does not ask again after an update
import ATCore
import Foundation

/// macOS sees each build of an app without a paid signature as a stranger, and would ask for the keychain password after every update.
/// So the old version leaves its few secrets for the new one, in a file only this person can read, in the temporary folder macOS keeps for them.
/// The new version takes them on its first start, puts them in the keychain as its own and removes the file.
public struct Handover: Sendable {
  public struct Secret: Codable, Equatable, Sendable { public let service: String, account: String, value: String; public init(service: String, account: String, value: String) { self.service = service; self.account = account; self.value = value } }
  let file: URL
  public init(name: String, folder: URL = FileManager.default.temporaryDirectory) { file = folder.appendingPathComponent("com.andthen.handover.\(name)") }

  public func leave(_ s: [Secret]) throws {
    clear()
    guard !s.isEmpty else { return }
    let data = try JSONEncoder().encode(s), fd = open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw ATError("The sign-in could not be handed over.") }
    let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    do { try h.write(contentsOf: data) } catch { clear(); throw error }
  }
  /// Read once: the file is gone afterwards, whatever was in it.
  public func take() -> [Secret] {
    defer { clear() }
    var s = stat()
    guard lstat(file.path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_uid == getuid(), s.st_mode & 0o077 == 0, let d = try? Data(contentsOf: file) else { return [] }
    return (try? JSONDecoder().decode([Secret].self, from: d)) ?? []
  }
  public func clear() { try? FileManager.default.removeItem(at: file) }
}
#endif
