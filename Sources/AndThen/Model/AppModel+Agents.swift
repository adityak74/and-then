import AppKit
import ATCore
import ATStudio
import SwiftUI

/// Everything an agent may ask for. None of it can change the draft.
extension AppModel: AgentHost {
  func handle(method: String, params p: [String: Any], agent: String) async throws -> [String: Any] {
    let name = String(agent.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)), who = ["", "you", "claude"].contains(name) ? "Agent" : name
    let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Answering \(who)")
    defer { ProcessInfo.processInfo.endActivity(activity) }
    arrive(who, method)
    defer { stay(who) }
    func text(_ k: String) throws -> String {
      guard let s = p[k] as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ATError("\(method) needs \"\(k)\" as text.") }
      return s
    }
    func number(_ k: String) throws -> Int { guard let n = (p[k] as? NSNumber)?.intValue, n >= 0 else { throw ATError("\(method) needs \"\(k)\" as a whole number, 0 or more.") }; return n }
    func here() throws -> Project { guard let x = project, screen == .writing else { throw ATError("No piece is open. Use list_projects and open_project first.") }; return x }
    /// Beats as they are this instant, not as they were before the last few keystrokes.
    func fresh() async throws { let x = try here(); if edits != 0 || beats.isEmpty { let t = String(editor.text), ps = panels, n = edits; let s = await Task.detached { AppModel.study(t, x.kind, ps) }.value; if edits == n, project?.id == x.id { take(s) } } }
    func beat() throws -> Beat { let i = try number("beat"); guard let b = beats.first(where: { $0.id == i }) else { throw ATError("There is no beat \(i). The draft has \(beats.count) beats now; get_state lists them.") }; return b }
    func place(_ quote: String) throws -> NSRange {
      let f = find(quote)
      if f.isEmpty { throw ATError("Those words are not in the draft. Read it again with read_draft and copy them exactly.") }
      if f.count > 1 { throw ATError("Those words appear \(f.count) times. Quote a few more words around them so there is only one place.") }
      return f[0]
    }

    switch method {
    case "get_state":
      var out: [String: Any] = ["controls": controls.list.map { ["id": $0.id, "label": $0.label, "shortcut": $0.shortcut] }]
      let sel = editor.view.selectedRange()
      if let x = project, screen == .writing {
        try await fresh()
        out["open"] = ["id": x.id, "title": x.title, "kind": x.kind.rawValue, "words": words, "chapters": chapters.map { ["index": $0.id, "title": $0.title] },
                       "beats": beats.map { b -> [String: Any] in
                         var d: [String: Any] = ["index": b.id, "chapter": b.chapter, "stale": stale.contains(b.id), "excerpt": String(b.text.prefix(90)).replacingOccurrences(of: "\n", with: " ")]
                         if let q = matches[b.id] { d["panel_id"] = q.id }
                         return d
                       }] as [String: Any]
        out["selection"] = sel.length > 0 ? editor.ns.substring(with: sel) : ""
        let par = editor.ns.paragraphRange(for: NSRange(location: min(sel.location, editor.length), length: 0))
        out["caret_paragraph"] = editor.ns.substring(with: par).trimmingCharacters(in: .newlines)
      } else { out["selection"] = ""; out["caret_paragraph"] = "" }
      if let c = card {
        var d: [String: Any] = ["lens": c.lens.rawValue, "passage": c.passage]
        switch c.phase { case .loading: d["state"] = "loading"; case .failed(let m): d["state"] = "failed"; d["error"] = m; case .result(let r): d["state"] = "ready"; d["result"] = json(r) }
        out["card"] = d
      }
      return out

    case "list_projects":
      if project != nil { flush() }
      let store = self.store
      let list = try await Task.detached { () -> [[String: Any]] in
        let f = ISO8601DateFormatter()
        return try store.projects().map { x in
          let t = try store.text(of: x.id)
          return ["id": x.id, "title": x.title, "kind": x.kind.rawValue, "words": Beats.words(t), "modified": f.string(from: x.modified), "last_line": LastLine.of(t).line, "panels": try store.panels(of: x.id).count, "finished": x.finished]
        }
      }.value
      return ["projects": list]

    case "create_project":
      guard let kind = WorkKind(rawValue: p["kind"] as? String ?? "") else { throw ATError("kind must be story, article, script or screenplay.") }
      let x = try store.create(title: try text("title"), kind: kind, text: p["text"] as? String ?? "")
      if screen == .drawer { refreshPieces() }
      return ["id": x.id]

    case "open_project":
      let id = try text("id")
      guard let x = try store.projects().first(where: { $0.id == id }) else { throw ATError("There is no piece with that id. list_projects gives the ids.") }
      guard project?.id == id || Date().timeIntervalSince(lastKey) > 5 else { throw ATError("The writer is in the middle of a sentence. Try again in a few seconds.") }
      if !prefs.chosenPaper { prefs.chosenPaper = true }
      open(id)
      return ["id": id, "title": x.title]

    case "read_draft":
      let id = p["id"] as? String ?? project?.id
      guard let id, let x = try store.projects().first(where: { $0.id == id }) else { throw ATError(p["id"] == nil ? "No piece is open. Give an id from list_projects." : "There is no piece with that id. list_projects gives the ids.") }
      let t = id == project?.id ? String(editor.text) : try store.text(of: id)
      guard p["chapter"] != nil || p["beat"] != nil else { return ["text": t] }
      let s = await Task.detached { Beats.split(t, kind: x.kind) }.value
      if p["beat"] != nil { let i = try number("beat"); guard let b = s.beats.first(where: { $0.id == i }) else { throw ATError("There is no beat \(i). This draft has \(s.beats.count).") }; return ["text": b.text] }
      let i = try number("chapter")
      guard let c = s.chapters.first(where: { $0.id == i }) else { throw ATError("There is no chapter \(i). This draft has \(s.chapters.count).") }
      return ["text": (t as NSString).substring(with: c.range)]

    case "leave_note":
      _ = try here(); let q = try text("quote"), body = try text("text"); _ = try place(q)
      let n = Note(author: who, kind: .note, quote: q, text: body); addNote(n)
      return ["note_id": n.id]
    case "reply_to_note":
      _ = try here(); let id = try text("note_id"), body = try text("text")
      guard let n = notes.first(where: { $0.id == id }) else { throw ATError("There is no note with that id on the open piece. list_notes gives the ids.") }
      return ["note_id": answered(n, body, by: who).id]
    case "get_story", "suggest_for_story":
      _ = try here(); try await fresh()
      guard let story else { throw ATError("No piece is open. Use list_projects and open_project first.") }
      return try story.handle(method: method, params: p, agent: who)
    case "look_up_word":
      guard let e = WordBook.shared.look(try text("word")) else { return ["found": false] }
      return ["word": e.word, "sound": e.sound ?? "", "senses": e.senses.map { ["word": $0.word, "part": $0.part, "meaning": $0.meaning, "examples": $0.examples, "synonyms": $0.synonyms, "opposites": $0.opposites] as [String: Any] }]
    case "propose_edit":
      _ = try here(); let q = try text("quote"), why = try text("why"); _ = try place(q)
      guard let r = p["replacement"] as? String else { throw ATError("propose_edit needs \"replacement\". Send empty text to suggest a cut.") }
      guard r != q else { throw ATError("The replacement is the same as the quote.") }
      let n = Note(author: who, kind: .proposal, quote: q, text: why, replacement: r); addNote(n)
      return ["note_id": n.id]
    case "list_notes":
      _ = try here()
      let f = ISO8601DateFormatter(), want = p["status"] as? String
      if let want, Note.Status(rawValue: want) == nil { throw ATError("status must be open, accepted or dismissed.") }
      return ["notes": notes.filter { want == nil || $0.status.rawValue == want }.map { n -> [String: Any] in
        var d: [String: Any] = ["id": n.id, "author": n.author, "kind": n.kind.rawValue, "quote": n.quote, "text": n.text, "status": n.status.rawValue, "created": f.string(from: n.created)]
        if let r = n.replacement { d["replacement"] = r }
        if let t = n.to { d["to"] = t }
        if let r = n.replyTo { d["reply_to"] = r }
        return d
      }]
    case "list_voice_notes":
      _ = try here()
      let f = ISO8601DateFormatter()
      return ["voice_notes": openVoices.map { ["id": $0.id, "text": $0.text ?? "", "tags": $0.tags ?? [], "quote": $0.quote, "seconds": $0.seconds, "created": f.string(from: $0.created)] as [String: Any] }]
    case "tag_voice_note":
      _ = try here(); let id = try text("voice_id"), new = VoiceNote.tidy(try text("tags").split(separator: ",").map(String.init))
      guard openVoices.contains(where: { $0.id == id }) else { throw ATError("There is no voice note with that id on the open piece. list_voice_notes gives the ids.") }
      guard !new.isEmpty else { throw ATError("tag_voice_note needs at least one tag.") }
      changeVoice(id) { $0.tags = new }
      return ["tags": new]
    case "point_at":
      _ = try here(); let r = try place(try text("quote")), label = String(try text("label").prefix(80)), id = "point-\(UUID().uuidString)"
      let old = pointers.filter { $0.author == who }.map(\.id)
      editor.view.marks = editor.view.marks.filter { !old.contains($0.id) } + [Mark(id: id, range: r, color: color(who), style: .highlight)]
      withAnimation(Motion.quick) { pointers = pointers.filter { $0.author != who } + [(id, who, label)] }
      Task {
        try? await Task.sleep(nanoseconds: 12_000_000_000)
        withAnimation(Motion.quick) { pointers.removeAll { $0.id == id } }
        editor.view.marks.removeAll { $0.id == id }
      }
      return [:]
    case "use_lens":
      _ = try here()
      guard let lens = Lens(rawValue: p["lens"] as? String ?? "") else { throw ATError("lens must be one of \(Lens.allCases.map(\.rawValue).joined(separator: ", ")).") }
      let ask = p["ask"] as? String ?? ""
      if lens == .ask, ask.isEmpty { throw ATError("The ask lens needs \"ask\": the question.") }
      var at: (String, NSRange)?
      if let q = p["quote"] as? String, !q.isEmpty { at = (q, try place(q)) }
      return ["result": json(try await run(lens, ask: ask, at: at, agent: who))]

    case "list_panels":
      _ = try here(); try await fresh()
      return ["panels": beats.compactMap { b in matches[b.id].map { ["id": $0.id, "beat": b.id, "style": $0.style.rawValue, "quote": $0.quote, "alt": $0.alt, "mood": $0.mood, "artist": $0.artist] as [String: Any] } }]
    case "draw_panel":
      _ = try here(); try await fresh()
      var style: PanelStyle?
      if let s = p["style"] as? String { guard let v = PanelStyle(rawValue: s) else { throw ATError("style must be one of \(PanelStyle.allCases.map(\.rawValue).joined(separator: ", ")).") }; style = v }
      return ["panel_id": try await draw(try beat(), style: style).id]
    case "set_panel_art":
      let x = try here(); try await fresh()
      let b = try beat(), alt = try text("alt"), mood = p["mood"] as? String ?? matches[b.id]?.mood ?? palette.mood ?? "#8A94A0"
      guard mood.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else { throw ATError("mood must look like #E8A33D.") }
      let quote = p["quote"] as? String ?? AppModel.caption(b.text)
      guard b.text.contains(quote) else { throw ATError("The quote is not in this beat. Captions are the writer's own words: copy up to about 14 of them exactly.") }
      guard quote.split(whereSeparator: \.isWhitespace).count <= 20, quote.count <= 160 else { throw ATError("That caption is too long. Copy at most about 14 words.") }
      var panel = Panel(beatText: b.text, style: x.style, quote: quote, alt: alt, mood: mood, artist: who)
      if let svg = p["svg"] as? [String: Any] {
        guard p["image_path"] == nil else { throw ATError("Send either image_path or svg, not both.") }
        panel.back = svg["back"] as? String ?? ""; panel.mid = svg["mid"] as? String ?? ""; panel.front = svg["front"] as? String ?? ""
        guard !panel.back.isEmpty else { throw ATError("svg needs \"back\", a setting that covers the whole panel.") }
        let parts = [panel.back, panel.mid, panel.front], draft = panel, folder = store.panelFolder(of: x.id)
        try await Task.detached { for f in parts where !f.isEmpty { try PanelArt.validate(fragment: f) }; _ = try PanelArt.layers(draft, folder: folder, width: 120) }.value
      } else {
        let file = "\(panel.id).png", folder = store.panelFolder(of: x.id), path = try text("image_path")
        try await Task.detached { try AppModel.bringIn(path, to: folder.appendingPathComponent(file)) }.value
        panel.imageFile = file
      }
      self.place(panel, for: b, in: x.id, cast: [])
      return ["panel_id": panel.id]
    case "make_reel":
      let x = try here()
      return ["path": try await makeReel(x.id, chapter: try number("chapter")) { _ in }.path]

    case "look_at_app":
      guard let w = window, let png = Snap.window(w) else { throw ATError("The window is not open. Ask the writer to open And Then.") }
      let dir = ATPaths.root.appendingPathComponent("Looks", isDirectory: true)
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      let old = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("look-") }.sorted { $0.lastPathComponent < $1.lastPathComponent }
      for u in old.dropLast(19) { try? FileManager.default.removeItem(at: u) }
      let u = dir.appendingPathComponent("look-\(Int(Date().timeIntervalSince1970 * 1000)).png")
      try png.write(to: u, options: .atomic)
      return ["png_path": u.path]
    case "set_agent_view":
      guard let on = p["on"] as? Bool else { throw ATError("set_agent_view needs \"on\" as true or false.") }
      agentView = on; if on { stir() }
      return [:]
    default: throw ATError("And Then has no method called \(method).")
    }
  }

  private func json<T: Encodable>(_ v: T) -> Any { (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(v))) ?? [:] }

  /// The first few words of a beat, cut where a thought ends if one ends soon enough.
  static func caption(_ t: String) -> String { Excerpt.caption(t) }

  /// Copies an agent's picture into the piece as a PNG, after making sure it really is a picture of a sensible size.
  nonisolated static func bringIn(_ path: String, to out: URL) throws {
    let u = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).resolvingSymlinksInPath()
    let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard v?.isRegularFile == true else { throw ATError("There is no image at \(u.path).") }
    guard (v?.fileSize ?? 0) <= 60_000_000 else { throw ATError("That image is larger than 60 MB. Send a smaller one.") }
    guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), CGImageSourceGetCount(s) > 0,
          let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 2400, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { throw ATError("That file is not an image And Then can read. Send a PNG or JPEG.") }
    guard i.width >= 240, i.height >= 320 else { throw ATError("That image is \(i.width) x \(i.height). Send one at least 240 x 320, upright 3:4.") }
    // Panels are 3:4; anything else is cropped around its middle.
    let w = min(i.width, i.height * 3 / 4), h = min(i.height, i.width * 4 / 3)
    guard let c = i.cropping(to: CGRect(x: (i.width - w) / 2, y: (i.height - h) / 2, width: w, height: h)), let png = NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:]) else { throw ATError("That image could not be copied.") }
    try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    try png.write(to: out, options: .atomic)
  }

  // MARK: Company

  private func arrive(_ who: String, _ method: String) {
    let doing: String
    switch method {
    case "leave_note", "propose_edit": doing = "is leaving a note"
    case "draw_panel", "set_panel_art": doing = "is drawing"
    case "reply_to_note": doing = "is answering"
    case "look_up_word": return
    case "suggest_for_story": doing = "has a thought about the story"
    case "make_reel": doing = "is making a reel"
    case "use_lens": doing = "is taking a look"
    case "point_at": doing = "is pointing"
    default: doing = "is reading"
    }
    timers["presence"]?.cancel(); timers["presence"] = nil
    let p = Presence(name: who, doing: doing)
    if presence?.name != who || presence?.doing != doing { withAnimation(Motion.quick) { presence = p } }
  }
  private func stay(_ who: String) { after("presence", 6) { [weak self] in withAnimation(Motion.quick) { self?.presence = nil } } }
}
