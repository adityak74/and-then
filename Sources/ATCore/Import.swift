import Foundation

/// Words out of a file somebody else's program wrote, whatever its age. The file itself is only ever read.
public enum Import {
  static let largest = 20_000_000
  public static let kinds: Set<String> = ["md", "markdown", "txt", "text", "fountain"]

  public static func read(_ u: URL) throws -> String {
    let name = u.lastPathComponent, info = try u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
    guard info.isRegularFile == true else { throw ATError("\(name) is not a text file.") }
    guard (info.fileSize ?? 0) <= largest else { throw ATError("\(name) is too large to open as one piece. Split it into parts and bring them in one at a time.") }
    guard let t = text(try Data(contentsOf: u)) else { throw ATError("\(name) could not be read as text.") }
    return t
  }

  /// nil when it is not text at all.
  static func text(_ d: Data) -> String? {
    guard let t = decode(d), !t.unicodeScalars.contains(where: { $0.value == 0 }) else { return nil }
    let plain = t.hasPrefix("\u{FEFF}") ? String(t.unicodeScalars.dropFirst()) : t
    return plain.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
  }

  private static func decode(_ d: Data) -> String? {
    if d.starts(with: [0xFF, 0xFE, 0, 0]) || d.starts(with: [0, 0, 0xFE, 0xFF]) { return String(data: d, encoding: .utf32) }
    if d.starts(with: [0xFF, 0xFE]) || d.starts(with: [0xFE, 0xFF]) { return String(data: d, encoding: .utf16) }
    // UTF-16 without its mark: every other byte of ordinary Latin text is zero.
    let head = [UInt8](d.prefix(2000)), zeros = (0...1).map { k in head.enumerated().filter { $0.offset % 2 == k && $0.element == 0 }.count }
    if head.count >= 4, d.count % 2 == 0, max(zeros[0], zeros[1]) * 5 > head.count, min(zeros[0], zeros[1]) * 20 < head.count { return String(data: d, encoding: zeros[1] > zeros[0] ? .utf16LittleEndian : .utf16BigEndian) }
    if let s = String(data: d, encoding: .utf8) { return s }
    if d.contains(0) { return nil }
    // Older files name no encoding. In Western text only a few bytes are above ASCII, and that is Windows-1252, unless it puts signs inside words
    // (Polish read that way does). The system's guess is good at the rest: Japanese, Chinese, Korean, Cyrillic, Greek.
    let western = String(data: d, encoding: .windowsCP1252) ?? String(data: d, encoding: .isoLatin1)
    let high = d.reduce(0) { $0 + ($1 >= 0x80 ? 1 : 0) }
    if let western, high * 4 < d.count, western.range(of: #"\p{L}[\p{So}\p{No}\p{Sc}\p{Sm}\p{Sk}¿¡]\p{L}"#, options: .regularExpression) == nil { return western }
    #if os(Windows)
    return Win.guess(d) ?? western
    #else
    var s: NSString?, lossy: ObjCBool = false
    let guess = NSString.stringEncoding(for: d, encodingOptions: [.allowLossyKey: false], convertedString: &s, usedLossyConversion: &lossy)
    return guess != 0 && !lossy.boolValue ? s as String? ?? western : western
    #endif
  }
}
