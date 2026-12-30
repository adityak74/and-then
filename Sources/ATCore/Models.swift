import Foundation

/// The kind of thing being written. Decides how text is split into beats and how it is styled.
public enum WorkKind: String, Codable, CaseIterable, Sendable {
  case story, article, script, screenplay
  public var fileExtension: String { self == .screenplay ? "fountain" : "md" }
  public var label: String { rawValue.capitalized }
}

/// A named look for the comic strip and reels.
public enum PanelStyle: String, Codable, CaseIterable, Sendable {
  case midnightInk, gouache, saturdayCartoon, paperTheatre, storyboard, twoInk
  public var label: String {
    switch self {
    case .midnightInk: return "Midnight ink"
    case .gouache: return "Gouache"
    case .saturdayCartoon: return "Saturday cartoon"
    case .paperTheatre: return "Paper theatre"
    case .storyboard: return "Storyboard pencil"
    case .twoInk: return "Two-ink print"
    }
  }
}

/// How a recurring person or place looks, so panels stay consistent.
public struct CastEntry: Codable, Equatable, Sendable {
  public var name: String
  public var look: String
  public init(name: String, look: String) { self.name = name; self.look = look }
}

/// Metadata of one piece of writing. The text itself lives beside it as a plain file.
public struct Project: Codable, Identifiable, Equatable, Sendable {
  public var id: String            // stable, folder name
  public var title: String
  public var kind: WorkKind
  public var created: Date
  public var modified: Date
  public var style: PanelStyle
  public var cast: [CastEntry]
  public var finished: Bool
  public var paper: String?        // the page it is written on; none until one is chosen or first opened
  public var ended: Date?          // when it was marked as finished; pieces finished before 0.1.3 have none
  public init(id: String = UUID().uuidString.lowercased(), title: String, kind: WorkKind, created: Date = Date(),
              modified: Date = Date(), style: PanelStyle = .midnightInk, cast: [CastEntry] = [], finished: Bool = false, ended: Date? = nil, paper: String? = nil) {
    self.id = id; self.title = title; self.kind = kind; self.created = created; self.modified = modified
    self.style = style; self.cast = cast; self.finished = finished; self.ended = ended; self.paper = paper
  }
}

/// A drawable stretch of text (one comic panel). Recomputed from the text; never persisted.
public struct Beat: Identifiable, Equatable, Sendable {
  public var id: Int               // index in the document
  public var chapter: Int          // index into chapters
  public var range: NSRange        // UTF-16 range in the full text
  public var text: String
  public init(id: Int, chapter: Int, range: NSRange, text: String) { self.id = id; self.chapter = chapter; self.range = range; self.text = text }
}
public struct Chapter: Identifiable, Equatable, Sendable {
  public var id: Int
  public var title: String         // "" when the text has no headings
  public var range: NSRange
  public init(id: Int, title: String, range: NSRange) { self.id = id; self.title = title; self.range = range }
}

/// One comic panel. Art layers are SVG fragments (inner elements, viewBox 0 0 900 1200) or a flat supplied image.
public struct Panel: Codable, Identifiable, Equatable, Sendable {
  public var id: String
  public var beatText: String      // text the panel was drawn from; used to re-match after edits
  public var style: PanelStyle
  public var quote: String         // verbatim words of the writer. Never model-written prose.
  public var alt: String
  public var mood: String          // "#RRGGBB", the light of the scene
  public var back: String, mid: String, front: String   // SVG fragments, may be ""
  public var imageFile: String?    // file name inside the project's panels/ folder, when art was supplied by an agent
  public var artist: String        // "claude", "codex", agent name
  public var created: Date
  public init(id: String = UUID().uuidString.lowercased(), beatText: String, style: PanelStyle, quote: String, alt: String, mood: String,
              back: String = "", mid: String = "", front: String = "", imageFile: String? = nil, artist: String = "claude", created: Date = Date()) {
    self.id = id; self.beatText = beatText; self.style = style; self.quote = quote; self.alt = alt; self.mood = mood
    self.back = back; self.mid = mid; self.front = front; self.imageFile = imageFile; self.artist = artist; self.created = created
  }
}

/// Something left in the margin. Agents and lenses may only ever leave notes or proposals; the writer applies them.
public struct Note: Codable, Identifiable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable { case note, proposal }
  public enum Status: String, Codable, Sendable { case open, accepted, dismissed }
  public var id: String
  public var author: String        // "you", "claude", or the agent's name
  public var kind: Kind
  public var quote: String         // verbatim anchor in the draft
  public var text: String
  public var replacement: String?  // proposals only
  public var status: Status
  public var created: Date
  public var to: String?           // the agent the writer is asking; nil for everyone
  public var replyTo: String?      // the note this one answers
  public init(id: String = UUID().uuidString.lowercased(), author: String, kind: Kind, quote: String, text: String,
              replacement: String? = nil, status: Status = .open, created: Date = Date(), to: String? = nil, replyTo: String? = nil) {
    self.id = id; self.author = author; self.kind = kind; self.quote = quote; self.text = text
    self.replacement = replacement; self.status = status; self.created = created; self.to = to; self.replyTo = replyTo
  }
}

/// A quick look through someone else's eyes. Number keys Cmd-1...Cmd-5, Cmd-K for `ask`.
public enum Lens: String, Codable, CaseIterable, Sendable {
  case pov, extend, factcheck, question, reader, ask
  public var label: String {
    switch self {
    case .pov: return "Another point of view"
    case .extend: return "Extend"
    case .factcheck: return "Fact check"
    case .question: return "Ask me something"
    case .reader: return "First reader"
    case .ask: return "Ask anything"
    }
  }
  public var key: String {
    switch self { case .pov: return "1"; case .extend: return "2"; case .factcheck: return "3"; case .question: return "4"; case .reader: return "5"; case .ask: return "k" }
  }
}
public struct LensRequest: Codable, Equatable, Sendable {
  public var lens: Lens
  public var passage: String       // selection, or the current paragraph
  public var before: String        // up to ~6000 characters of preceding text
  public var after: String         // up to ~1500 characters of following text
  public var title: String
  public var kind: WorkKind
  public var ask: String           // free text for .ask, or the chosen person for .pov; "" otherwise
  public init(lens: Lens, passage: String, before: String = "", after: String = "", title: String, kind: WorkKind, ask: String = "") {
    self.lens = lens; self.passage = passage; self.before = before; self.after = after; self.title = title; self.kind = kind; self.ask = ask
  }
}
public struct LensSource: Codable, Equatable, Sendable {
  public var title: String, url: String
  public init(title: String, url: String) { self.title = title; self.url = url }
}
public struct LensItem: Codable, Equatable, Sendable {
  public var label: String         // e.g. the person's name, the claim, "Closer in"
  public var text: String
  public var verdict: String?      // factcheck only: "holds", "wrong", "unclear"
  public var sources: [LensSource]?
  public init(label: String, text: String, verdict: String? = nil, sources: [LensSource]? = nil) { self.label = label; self.text = text; self.verdict = verdict; self.sources = sources }
}
public struct LensResult: Codable, Equatable, Sendable {
  public var headline: String
  public var items: [LensItem]
  public var others: [String]      // pov: other people whose view could be tried
  public init(headline: String, items: [LensItem], others: [String] = []) { self.headline = headline; self.items = items; self.others = others }
}

/// Which model does the thinking: a command the writer already has signed in, or a model on this Mac.
public struct ModelSettings: Codable, Equatable, Sendable {
  public enum Provider: String, Codable, CaseIterable, Sendable { case claude, codex, local, custom }
  public var provider: Provider
  public var model: String         // alias passed to the CLI; "" = the CLI's default
  /// These two count only for a model on this Mac. They are optional so that settings saved by older versions still open.
  public var think: Bool?          // let it reason before it answers
  public var artist: Provider?     // who draws; nil = nobody
  public var customCommand: String // shell command: prompt on stdin, JSON on stdout
  public init(provider: Provider = .claude, model: String = "opus", customCommand: String = "") { self.provider = provider; self.model = model; self.customCommand = customCommand }
  public var draws: Bool { provider != .local || artist != nil }
  /// The settings to draw with.
  public var forDrawing: ModelSettings {
    guard provider == .local, let artist, artist != .local else { return self }
    return ModelSettings(provider: artist, model: artist == .claude ? "opus" : "", customCommand: customCommand)
  }
}

public struct ATError: LocalizedError, Equatable, Sendable {
  public var message: String
  public init(_ message: String) { self.message = message }
  public var errorDescription: String? { message }
}
