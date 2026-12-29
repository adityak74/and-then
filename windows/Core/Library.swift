import ATCore
import ATStore
import Foundation

extension Core {
  /// The pieces and their text.
  static let library: [String: Quick] = [
    "paths": { _, _ in ["root": Win.path(ATPaths.root), "library": Win.path(ATPaths.library), "hooks": Win.path(ATPaths.hooks)] },
    "projects": { c, _ in try plain(c.store.projects()) },
    "create": { c, p in try plain(c.store.create(title: p.string("title"), kind: p.value("kind"), text: p.maybe("text") ?? "")) },
    "save": { c, p in try c.store.save(p.value("project")); return true },
    "text": { c, p in try c.store.text(of: p.string("id")) },
    "saveText": { c, p in try c.store.saveText(p.string("text"), for: p.string("id")); return true },
  ]
}
