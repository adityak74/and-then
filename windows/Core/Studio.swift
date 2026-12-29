import ATCore
import ATStudio
import Foundation

extension Core {
  static let studioQuick: [String: Quick] = [
    "settings": { c, p in c.settings.set(try p.value("model")); return true },
    "lenses": { _, _ in Lens.allCases.map { ["id": $0.rawValue, "label": $0.label, "key": $0.key] } },
    "styles": { _, _ in PanelStyle.allCases.map { ["id": $0.rawValue, "label": $0.label] } },
    "checkSvg": { _, p in try PanelArt.validate(fragment: p.string("svg")); return true },
  ]
  static let studioSlow: [String: Slow] = [
    "status": { c, _ in let s = await c.studio.status(); return ["ready": s.ready, "message": s.message] },
    "models": { _, _ in try await LocalModels().list().map { ["name": $0.name, "size": $0.size, "thinks": $0.thinks] as Object } },
    "look": { c, p in try plain(await c.studio.look(p.value("request"))) },
    "draw": { c, p in
      let b: Object = try { guard let b = p.all["beat"] as? Object else { throw ATError("beat is missing.") }; return b }(), q = Params(b), t = try q.string("text")
      let beat = Beat(id: try q.int("id"), chapter: try q.int("chapter"), range: NSRange(location: 0, length: t.utf16.count), text: t)
      let r = try await c.studio.draw(beat: beat, project: await c.withCast(p.value("project")), before: p.maybe("before") ?? "", style: p.value("style"))
      return ["panel": try plain(r.panel), "cast": try plain(r.cast)]
    },
  ]
}

final class Box<T>: @unchecked Sendable {
  private var v: T
  private let lock = NSLock()
  init(_ v: T) { self.v = v }
  func get() -> T { lock.withLock { v } }
  func set(_ n: T) { lock.withLock { v = n } }
}
