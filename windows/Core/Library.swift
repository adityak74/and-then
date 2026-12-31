import ATCore
import ATStore
import Foundation

func path(_ u: URL) -> String {
  #if os(Windows)
  Win.path(u)
  #else
  u.path
  #endif
}

extension Core {
  /// Never named and never written on: no words now or in its history, no notes, no drawings.
  func blank(_ p: Project) -> Bool {
    guard WorkKind.allCases.contains(where: { p.title == "Untitled \($0.label)" }), let t = try? store.text(of: p.id), t.allSatisfy(\.isWhitespace) else { return false }
    return (try? store.notes(of: p.id).isEmpty && store.voices(of: p.id).isEmpty && store.panels(of: p.id).isEmpty && store.snapshots(of: p.id).isEmpty) ?? false
  }

  /// The pieces and their text.
  static let library: [String: Quick] = [
    "paths": { _, _ in ["root": path(ATPaths.root), "library": path(ATPaths.library), "hooks": path(ATPaths.hooks)] },
    "began": { c, _ in c.crash.begin() },                 // true when the last run ended badly
    "ended": { c, _ in c.crash.end(); return true },
    "projects": { c, _ in try plain(c.store.projects()) },
    "create": { c, p in try plain(c.store.create(title: p.string("title"), kind: p.value("kind"), text: p.maybe("text") ?? "")) },
    // A page of this kind that nobody ever wrote on, to be used again.
    "blank": { c, p in
      let kind: WorkKind = try p.value("kind")
      guard let old = try c.store.projects().first(where: { $0.kind == kind && c.blank($0) }) else { return [:] as Object }
      return ["id": old.id]
    },
    "save": { c, p in try c.store.save(p.value("project")); return true },
    "text": { c, p in try c.store.text(of: p.string("id")) },
    "saveText": { c, p in try c.store.saveText(p.string("text"), for: p.string("id")); return true },
    "notes": { c, p in try plain(c.store.notes(of: p.string("id"))) },
    "saveNotes": { c, p in try c.store.saveNotes(p.value("notes"), for: p.string("id")); return true },
    "voices": { c, p in try plain(c.store.voices(of: p.string("id"))) },
    "saveVoices": { c, p in try c.store.saveVoices(p.value("voices"), for: p.string("id")); return true },
    "tidyTags": { _, p in VoiceNote.tidy(try p.string("tags").split(separator: ",").map(String.init)) },
    "panels": { c, p in try plain(c.store.panels(of: p.string("id"))) },
    "savePanels": { c, p in try c.store.savePanels(p.value("panels"), for: p.string("id")); return true },
    "panelFolder": { c, p in path(c.store.panelFolder(of: try p.string("id"))) },
    "trash": { c, p in try c.store.trash(p.string("id")); return true },
    "trashed": { c, _ in c.store.trashed().map { ["entry": $0.entry, "title": $0.project.title, "words": $0.words, "date": $0.date.timeIntervalSinceReferenceDate] as Object } },
    "putBack": { c, p in try plain(c.store.putBack(p.string("entry"))) },
    "snapshots": { c, p in try plain(c.store.snapshots(of: p.string("id"))) },
    "snapshotText": { c, p in try c.store.snapshotText(p.value("snapshot"), of: p.string("id")) },
    "takeSnapshot": { c, p in try c.store.takeSnapshot(of: p.string("id"), reason: p.string("reason")); return true },
    "import": { _, p in try Import.read(URL(fileURLWithPath: p.string("path"))) },
    "newNote": { _, p in try plain(Note(author: p.string("author"), kind: p.value("kind"), quote: p.string("quote"), text: p.string("text"), replacement: p.maybe("replacement"), to: p.maybe("to"), replyTo: p.maybe("replyTo"))) },
    "anchor": { _, p in Excerpt.anchor(try p.string("text")) },
    "caption": { _, p in Excerpt.caption(try p.string("text")) },
    "word": { _, p in
      guard let e = WordBook.shared.look(try p.string("word")) else { return ["found": false] }
      return ["word": e.word, "sound": e.sound ?? "", "senses": e.senses.map { ["word": $0.word, "part": $0.part, "meaning": $0.meaning, "examples": $0.examples, "synonyms": $0.synonyms, "opposites": $0.opposites] as Object }]
    },
    "wordAt": { _, p in
      // The whole word around a place, by the rules of its language.
      let s = try p.string("text") as NSString, at = try p.int("at")
      #if os(Windows)
      let all = Win.pieces(s, .words)
      #else
      var all: [NSRange] = []
      s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: .byWords) { _, r, _, _ in all.append(r) }
      #endif
      guard let r = all.first(where: { $0.location <= at && at <= NSMaxRange($0) }) else { return [:] as Object }
      return ["start": r.location, "length": r.length]
    },
  ]

  static let librarySlow: [String: Slow] = [
    // Everything the drawer shows, newest first.
    "pieces": { c, p in
      let open = p.maybe("open")
      return try c.store.projects().filter { $0.id == open || !c.blank($0) }.map { p -> Object in
        let t = (try? c.store.text(of: p.id)) ?? "", l = LastLine.of(t), panels = (try? c.store.panels(of: p.id)) ?? []
        var o: Object = ["project": try plain(p), "lastLine": l.line, "caret": l.end, "words": Beats.words(t), "panels": try plain(Array(panels.suffix(3))), "panelCount": panels.count]
        if !p.finished, let n = NextLine.of((try? c.store.notes(of: p.id)) ?? []) { o["next"] = n }
        return o
      }
    },
    // What a text is made of. Beats and chapters are places in it.
    "study": { _, p in
      let t = try p.string("text"), s = Beats.split(t, kind: try p.value("kind"))
      try Task.checkCancellation()
      var o: Object = ["words": Beats.words(t), "chapters": s.chapters.map { ["id": $0.id, "title": $0.title, "start": $0.range.location, "length": $0.range.length] as Object },
                       "beats": s.beats.map { ["id": $0.id, "chapter": $0.chapter, "start": $0.range.location, "length": $0.range.length] as Object }]
      if p.all["panels"] != nil {
        let panels: [Panel] = try p.value("panels"), m = Beats.match(beats: s.beats, panels: panels)
        o["matches"] = Dictionary(uniqueKeysWithValues: m.map { (String($0.key), $0.value.id) })
        o["stale"] = s.beats.filter { b in m[b.id].map { Beats.isStale($0, for: b) } ?? false }.map(\.id)
      }
      return o
    },
  ]
}
