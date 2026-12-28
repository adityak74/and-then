import ATCore
import Foundation

/// `story.json` in the project folder. Written whole or not at all. If another device's version arrived in the meantime, both are combined.
public final class StoryStore: @unchecked Sendable {
  public let file: URL
  private let lock = NSLock()
  private var seen: Data?, agreed: [String: String]?      // what was on disk when we last looked, and the writer's decisions in it
  public init(folder: URL) { file = folder.appendingPathComponent("story.json") }

  /// Never fails: what cannot be read is set aside as `story.damaged-….json`, and the rest is kept.
  public func load() -> StoryMemory {
    lock.withLock {
      seen = try? Data(contentsOf: file)
      let m = seen.map(recover) ?? StoryMemory()
      agreed = m.decisions
      return m
    }
  }
  /// Saves, and returns what was saved: `memory`, together with anything sync put there since.
  @discardableResult public func save(_ memory: StoryMemory) throws -> StoryMemory {
    try lock.withLock {
      let disk = try? Data(contentsOf: file)
      var m = memory
      if let disk, disk != seen { m = StoryMemory.combine(mine: memory, theirs: recover(disk), base: agreed).memory }
      let e = JSONEncoder()
      e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      let data = try e.encode(m)
      if data != disk {
        guard FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path) else { throw ATError("The folder of this piece is gone, so its story notes were not saved.") }
        try data.write(to: file, options: .atomic)
      }
      seen = data; agreed = m.decisions
      return m
    }
  }
  /// True when somebody else has written the file since we last looked.
  public var isStale: Bool { lock.withLock { (try? Data(contentsOf: file)) != seen } }

  private func recover(_ data: Data) -> StoryMemory {
    let got = StoryMemory.read(data)
    if got == nil || got!.damaged || got!.memory.version > StoryMemory().version {
      let aside = file.deletingPathExtension().appendingPathExtension("damaged-\(StoryText.hash(String(decoding: data, as: UTF8.self))).json")
      if !data.isEmpty, !FileManager.default.fileExists(atPath: aside.path) { try? data.write(to: aside, options: .atomic) }
    }
    return got?.memory ?? StoryMemory()
  }
}
