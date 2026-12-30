import AppKit
import ATCore
import ATStudio
import SwiftUI

extension AppModel {
  // MARK: The strip

  func restrip() {
    guard let p = project else { strip.set([]); return }
    strip.finished = p.finished
    var s: [Slot] = []
    let drawing = jobs.map { j in beats.last { $0.range.location <= j.range.location }?.id ?? 0 }
    for b in beats {
      if let i = drawing.firstIndex(of: b.id) { s.append(Slot(id: "draw-\(jobs[i].id)", kind: .drawing, beat: b.id, range: b.range, words: AppModel.opening(b.text))) }
      else if let panel = matches[b.id] { s.append(Slot(id: panel.id, kind: .panel(panel, stale: project?.finished != true && stale.contains(b.id)), beat: b.id, range: b.range, words: panel.quote)) }
    }
    s.append(Slot(id: "end-\(p.id)", kind: .end, beat: nil, range: NSRange(location: editor.length, length: 0), words: ""))
    let same = s.map(\.id) == strip.slots.map(\.id)
    if same || strip.slots.isEmpty { strip.set(s) } else { withAnimation(Motion.room) { strip.set(s) } }
  }
  static func opening(_ t: String) -> String {
    let w = t.split(whereSeparator: \.isWhitespace)
    return w.count < 3 ? String(t.prefix(30)) : w.prefix(8).joined(separator: " ") + (w.count > 8 ? " …" : "")
  }

  var undrawn: [Beat] { beats.filter { matches[$0.id] == nil && !drawn(by: $0) } }
  private func drawn(by b: Beat) -> Bool { jobs.contains { NSLocationInRange($0.range.location, b.range) } }

  /// Hides whatever stands beside the page, or brings it back.
  func toggleInspector() { withAnimation(Motion.room) { prefs.stripOn.toggle() } }
  var stripShown: Bool { prefs.stripOn && side == .strip }
  func toggleStrip() { if stripShown { toggleInspector() } else { show(.strip) } }

  /// Draws the beat being written, after a pause, and only if it has something to show.
  func autoDraw() {
    guard prefs.step == .done, stripShown, prefs.autoDraw, prefs.model.draws, screen == .writing, !focusMode, jobs.isEmpty, queue == nil, NSApp.isActive || Prefs.isTest,
          let b = caretBeat, matches[b.id] == nil, Beats.words(b.text) >= 40, !refused.contains(b.text.hashValue) else { return }
    drawTask = Task { do { _ = try await draw(b) } catch { if !(error is CancellationError) { refused.insert(b.text.hashValue) } } }
  }
  /// What the writer asks for with a button. Drawing the same beat again replaces its panel.
  func drawBeat(_ b: Beat?, style: PanelStyle? = nil) {
    guard let b else { say("Write a few lines first. A panel draws what is already on the page."); return }
    if !stripShown { show(.strip) }
    Task { do { _ = try await draw(b, style: style) } catch { if !(error is CancellationError) { say(plain(error)) } } }
  }
  func drawEverything() {
    let todo = undrawn.map(\.text)
    guard !todo.isEmpty else { say("Everything so far is drawn."); return }
    if !stripShown { show(.strip) }
    queue = (0, todo.count)
    drawTask?.cancel()
    drawTask = Task {
      for (i, t) in todo.enumerated() {
        guard !Task.isCancelled else { break }
        queue = (i, todo.count)
        guard let b = beats.first(where: { $0.text == t }) else { continue }
        do { _ = try await draw(b) } catch { if !(error is CancellationError) { say(plain(error)) }; break }
      }
      queue = nil
    }
  }
  func stopDrawing() { drawTask?.cancel(); queue = nil }

  /// Draws one beat and puts the panel in the strip. Cancelling the task stops the drawing.
  @discardableResult func draw(_ b: Beat, style: PanelStyle? = nil) async throws -> Panel {
    guard let p = project else { throw ATError("No piece is open.") }
    guard !drawn(by: b) else { throw ATError("That beat is being drawn right now.") }
    let job = DrawJob(range: b.range, text: b.text, style: style ?? p.style)
    jobs.append(job); restrip()
    defer { jobs.removeAll { $0.id == job.id }; if project?.id == p.id { restrip() } }
    do {
      let r = try await studio.draw(beat: b, project: withCast(p), before: before(b.range.location), style: style ?? p.style)
      try Task.checkCancellation()
      jobs.removeAll { $0.id == job.id }
      place(r.panel, for: b, in: p.id, cast: r.cast)
      return r.panel
    } catch {
      if !(error is CancellationError) { emit(.panelFailed, ["id": p.id, "beat": String(b.id), "error": plain(error)]) }
      throw error
    }
  }
  func before(_ at: Int) -> String { let a = max(0, at - 6000); return editor.ns.substring(with: NSRange(location: a, length: at - a)) }

  /// Files a finished panel with its piece, even if the writer has moved on to another one meanwhile.
  func place(_ panel: Panel, for b: Beat, in id: String, cast: [CastEntry]) {
    do {
      var all = project?.id == id ? panels : try store.panels(of: id)
      if project?.id == id { let old = beats.first { $0.text == b.text || $0.id == b.id && NSIntersectionRange($0.range, b.range).length > 0 }.flatMap { matches[$0.id]?.id }; all.removeAll { $0.id == old } }
      all.append(panel)
      try store.savePanels(all, for: id)
      if !cast.isEmpty { change(id) { p in for c in cast { if let i = p.cast.firstIndex(where: { $0.name == c.name }) { p.cast[i] = c } else { p.cast.append(c) } } } }
      if project?.id == id { panels = all; study() }
      emit(.panelDrawn, ["id": id, "panel_id": panel.id, "beat": String(b.id), "artist": panel.artist])
    } catch { say(plain(error)) }
  }
  func removePanel(_ id: String) {
    guard let p = project else { return }
    panels.removeAll { $0.id == id }
    do { try store.savePanels(panels, for: p.id) } catch { say(plain(error)) }
    study()
  }

  // MARK: Other styles

  func tryStyles(_ b: Beat?) {
    guard let p = project, let b = b ?? caretBeat else { say("Write a few lines first. A panel draws what is already on the page."); return }
    let now = matches[b.id]?.style ?? p.style, all = PanelStyle.allCases
    let i = all.firstIndex(of: now)!
    tries = (1...3).map { StyleTry(style: all[(i + $0) % all.count]) }
    showing = .styles(b)
    triesTask?.cancel()
    let studio = self.studio, before = before(b.range.location), cast = withCast(p)
    triesTask = Task {
      await withTaskGroup(of: (PanelStyle, Result<(Panel, [CastEntry]), Error>).self) { g in
        for t in tries { g.addTask { do { let r = try await studio.draw(beat: b, project: cast, before: before, style: t.style); return (t.style, .success((r.panel, r.cast))) } catch { return (t.style, .failure(error)) } } }
        for await (s, r) in g {
          guard !Task.isCancelled, let k = tries.firstIndex(where: { $0.style == s }) else { continue }
          withAnimation(Motion.quick) { switch r { case .success(let v): tries[k].panel = v.0; case .failure(let e): tries[k].error = plain(e) } }
        }
      }
    }
  }
  func pick(_ t: StyleTry, for b: Beat) {
    guard let p = project, let panel = t.panel else { return }
    place(panel, for: b, in: p.id, cast: []); change(p.id) { $0.style = t.style }
    endTries()
  }
  func endTries() { triesTask?.cancel(); tries = []; showing = nil }

  // MARK: Reels

  func reelPanels(_ id: String, chapter: Int) throws -> (Project, String, [Panel], last: Bool) {
    guard let p = try store.projects().first(where: { $0.id == id }) else { throw ATError("That piece is not in the library any more.") }
    if project?.id == id { flush() }
    let s = AppModel.study(try store.text(of: id), p.kind, try store.panels(of: id))
    guard let c = s.chapters.first(where: { $0.id == chapter }) else { throw ATError("There is no chapter \(chapter). This piece has \(s.chapters.count).") }
    let ps = s.beats.filter { $0.chapter == chapter }.compactMap { s.matches[$0.id] }
    guard !ps.isEmpty else { throw ATError(s.chapters.count > 1 ? "This chapter has no panels yet. A reel plays the panels you have, so draw one first." : "There are no panels yet. A reel plays the panels you have, so draw one first.") }
    return (p, c.title, ps, c.id == s.chapters.last?.id)
  }
  /// Renders the chapter's existing panels. Draws nothing new.
  func makeReel(_ id: String, chapter: Int, progress: @escaping @MainActor (Double) -> Void) async throws -> URL {
    let (p, chapterTitle, ps, last) = try reelPanels(id, chapter: chapter)
    try FileManager.default.createDirectory(at: ATPaths.reels, withIntermediateDirectories: true)
    let name = [p.title, chapterTitle].filter { !$0.isEmpty }.joined(separator: ", ").components(separatedBy: CharacterSet(charactersIn: "/:\\\n")).joined(separator: " ")
    let out = ATPaths.reels.appendingPathComponent(String(name.prefix(110)) + ".mp4"), part = ATPaths.reels.appendingPathComponent(".\(UUID().uuidString).mp4")
    defer { try? FileManager.default.removeItem(at: part) }
    try await ReelRenderer.render(title: p.title, chapter: chapterTitle, panels: ps, folder: store.panelFolder(of: id), finished: p.finished && last, to: part) { v in Task { @MainActor in progress(v) } }
    try Task.checkCancellation()
    _ = try? FileManager.default.removeItem(at: out)
    try FileManager.default.moveItem(at: part, to: out)
    emit(.reelReady, ["id": id, "chapter": String(chapter), "path": out.path])
    return out
  }
  func playReel(_ id: String, chapter: Int) {
    do {
      let (p, c, _, _) = try reelPanels(id, chapter: chapter)
      reel = ReelState(title: p.title, chapter: c); showing = .reel
      reelTask?.cancel()
      reelTask = Task {
        do { let u = try await makeReel(id, chapter: chapter) { v in if self.reel?.url == nil { self.reel?.progress = v } }; withAnimation(Motion.quick) { reel?.url = u } }
        catch { if !(error is CancellationError) { reel?.error = plain(error) } }
      }
    } catch { say(plain(error)) }
  }
  func endReel() { reelTask?.cancel(); reel = nil; showing = nil }
}
