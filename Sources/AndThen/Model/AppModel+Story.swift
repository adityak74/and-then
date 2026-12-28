import ATCore
import ATStory
import Combine
import SwiftUI

/// The living story of the open piece: told what the writer does, shown beside the page, and otherwise left alone.
extension AppModel {
  func beginStory(_ p: Project) {
    let box = prefs.modelBox
    let s = StoryModel(folder: ATPaths.library.appendingPathComponent(p.id, isDirectory: true), project: p, settings: { box.get() })
    s.readsAlong = prefs.readAlong
    story = s; touched = []; noticed = nil
    storyWatch = s.$notice.sink { [weak self] n in MainActor.assumeIsolated { self?.noticed = n } }
  }
  /// Everything it knows is on disk when this returns.
  func endStory() { storyWatch = nil; story?.stop(); story?.flush(); story = nil; noticed = nil; touched = [] }

  /// Remembers where the writer has worked. A long paste is not read by itself: Story offers to read it instead.
  func touch(_ r: NSRange, _ delta: Int) {
    guard delta < 4000 else { return }
    if let i = touched.firstIndex(where: { $0.location <= r.location && NSMaxRange($0) + 1 >= r.location }) { touched[i] = NSUnionRange(touched[i], r) } else { touched.append(r) }
  }
  /// Hands over the beats that were worked on: those the caret has left, and after a pause the one it is in.
  func settleStory(paused: Bool) {
    guard let story, prefs.step == .done, !touched.isEmpty else { return }
    let here = caretBeat?.id
    var still: [NSRange] = []
    for b in beats {
      // What was written before the first run was over is short, and would otherwise never be read.
      let worked = touched.contains { NSIntersectionRange($0, b.range).length > 0 || NSLocationInRange($0.location, b.range) || NSMaxRange(b.range) == $0.location } || (paused && words <= 400)
      guard worked else { continue }
      if paused || b.id != here { story.settle(beat: b.id) } else { still.append(b.range) }
    }
    touched = still
  }

  /// The one line at the foot of the page belongs to the first run, then to "And then?", and only then to the story.
  var storyLine: StoryModel.Notice? {
    guard let noticed, foot == nil, greeting == nil, leaving == nil, needs == nil, prefs.step == .done, !(side == .story && prefs.stripOn && !focusMode) else { return nil }
    return noticed
  }

  func show(_ s: InspectorSide) {
    if focusMode { setFocus(false) }
    withAnimation(Motion.room) { side = s; prefs.stripOn = true }
  }
  /// Scrolls to words of the draft and marks them for a moment. The caret stays where the writer left it.
  func showWords(_ quote: String) {
    let near = editor.view.selectedRange().location
    guard let r = find(quote).min(by: { abs($0.location - near) < abs($1.location - near) }) else { say("Those words are no longer in the draft."); return }
    editor.center(r.location)
    shown = true
    editor.view.marks = editor.view.marks.filter { $0.id != AppModel.shownMark } + [Mark(id: AppModel.shownMark, range: r, color: palette.c.accent, style: .highlight)]
    after("shown", 4) { [weak self] in guard let self else { return }; self.shown = false; self.editor.view.marks.removeAll { $0.id == AppModel.shownMark } }
  }
  static let shownMark = "shown"

  /// How people and places look: what the page says or the writer confirmed comes first, then what earlier panels settled on.
  func withCast(_ p: Project) -> Project {
    guard let told = story?.castForPanels(), !told.isEmpty, project?.id == p.id else { return p }
    var q = p
    q.cast = told + p.cast.filter { c in !told.contains { $0.name.caseInsensitiveCompare(c.name) == .orderedSame } }
    return q
  }
}
