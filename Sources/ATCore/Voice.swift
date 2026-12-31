import Foundation

/// Something the writer said out loud and left beside the page. The recording is `voice/<id>.m4a`; these are kept in `voice.json`,
/// apart from the other notes, so that a version of the app that knows nothing of them cannot lose them.
public struct VoiceNote: Codable, Identifiable, Equatable, Sendable {
  public var id: String
  public var quote: String         // words of the draft it stands beside; "" when there were none
  public var at: Int               // where that was, in UTF-16 units, for when those words are gone
  public var text: String?         // what was said; nil until it has been heard, "" when there were no words
  public var tags: [String]?       // nil until somebody has sorted it
  public var seconds: Double
  public var status: Note.Status   // open, or dismissed once it was removed
  public var created: Date
  public init(id: String = UUID().uuidString.lowercased(), quote: String = "", at: Int = 0, text: String? = nil, tags: [String]? = nil, seconds: Double = 0, status: Note.Status = .open, created: Date = Date()) {
    self.id = id; self.quote = quote; self.at = at; self.text = text; self.tags = tags; self.seconds = seconds; self.status = status; self.created = created
  }
  public var file: String { "\(id).m4a" }

  /// Tags as they are kept: short, lower case, each once, no more than five.
  public static func tidy(_ tags: [String]) -> [String] {
    var seen = Set<String>()
    return Array(tags.compactMap { t -> String? in
      let words = t.lowercased().split { $0.isWhitespace || $0 == "," || $0 == "#" }.prefix(3).joined(separator: " ")
      let s = String(words.prefix(24)).trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
      return s.isEmpty || !seen.insert(s).inserted ? nil : s
    }.prefix(5))
  }
}
