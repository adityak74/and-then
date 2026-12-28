import Foundation

/// How sure we are. The app must never let a guess turn into a fact.
public enum Standing: String, Codable, CaseIterable, Sendable {
  case established   // the writer's words say it; `quote` is verbatim in the draft, checked by code, not by a model
  case inferred      // an interpretation; stays one until the writer confirms it
  case open          // a question neither the writer nor the draft has answered
  case possible      // a suggestion; never canon unless the writer adopts it
}
/// What the writer did with an entry. Only the writer can change this.
public enum WriterCall: String, Codable, Sendable { case none, confirmed, dismissed, kept }

public struct StoryEntry: Codable, Identifiable, Equatable, Sendable {
  public var id: String
  public var standing: Standing
  public var text: String              // one plain sentence, in the language of the draft
  public var quote: String             // the words it rests on; required for .established, "" when none
  public var chapter: Int              // where the quote was when last seen
  public var call: WriterCall
  public var onPage: Bool              // false once the quote has been edited out of the draft
  public var author: String            // "claude", "you", or an agent's name
  public var created: Date
  public init(id: String = UUID().uuidString.lowercased(), standing: Standing, text: String, quote: String = "", chapter: Int = 0,
              call: WriterCall = .none, onPage: Bool = true, author: String = "claude", created: Date = Date()) {
    self.id = id; self.standing = standing; self.text = text; self.quote = quote; self.chapter = chapter
    self.call = call; self.onPage = onPage; self.author = author; self.created = created
  }
}
public struct StoryElement: Codable, Identifiable, Equatable, Sendable {
  /// For articles `idea` holds claims and arguments, and `person` the people cited.
  public enum Kind: String, Codable, CaseIterable, Sendable { case person, place, thing, idea }
  public var id: String
  public var kind: Kind
  public var name: String              // as the draft calls it, or a plain description: "Unknown woman"
  public var aliases: [String]
  public var line: String              // one line: role and what is known
  public var entries: [StoryEntry]     // oldest first: this is how the element evolves
  public var nameIsWriters: Bool       // the writer renamed it; models must leave the name alone
  public var call: WriterCall          // .none = a draft card, .confirmed = kept, .dismissed = never offer again
  public init(id: String = UUID().uuidString.lowercased(), kind: Kind, name: String, aliases: [String] = [], line: String = "",
              entries: [StoryEntry] = [], nameIsWriters: Bool = false, call: WriterCall = .none) {
    self.id = id; self.kind = kind; self.name = name; self.aliases = aliases; self.line = line
    self.entries = entries; self.nameIsWriters = nameIsWriters; self.call = call
  }
}
public struct StoryLink: Codable, Identifiable, Equatable, Sendable {
  public var id: String, from: String, to: String   // element ids
  public var entry: StoryEntry
  public init(id: String = UUID().uuidString.lowercased(), from: String, to: String, entry: StoryEntry) { self.id = id; self.from = from; self.to = to; self.entry = entry }
}
public struct StoryEvent: Codable, Identifiable, Equatable, Sendable {
  public var id: String
  public var when: String              // the story's own time if stated ("twelve years ago"), else ""
  public var who: [String]             // element ids
  public var entry: StoryEntry
  public init(id: String = UUID().uuidString.lowercased(), when: String = "", who: [String] = [], entry: StoryEntry) { self.id = id; self.when = when; self.who = who; self.entry = entry }
}
/// Two places in the draft that disagree. Both quotes are verbatim.
public struct StoryClash: Codable, Identifiable, Equatable, Sendable {
  public var id: String, text: String, first: String, second: String, call: WriterCall
  public init(id: String = UUID().uuidString.lowercased(), text: String, first: String, second: String, call: WriterCall = .none) { self.id = id; self.text = text; self.first = first; self.second = second; self.call = call }
}
/// Everything the app understands about one piece. Lives in the project folder as `story.json`.
public struct StoryMemory: Codable, Equatable, Sendable {
  public var version = 1
  public var elements: [StoryElement] = []
  public var links: [StoryLink] = []
  public var events: [StoryEvent] = []
  public var threads: [StoryEntry] = []    // open questions, themes and patterns of the whole piece
  public var clashes: [StoryClash] = []
  public var read: [String: String] = [:]  // fingerprints of beats already read, so only new writing is sent
  public init() {}
}
