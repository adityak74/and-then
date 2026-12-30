import AppKit
import ATCore
import SwiftUI

/// What the views around the text need to know about it. Changes on every scroll, so only small views read it.
@MainActor @Observable final class EditorGeometry {
  var scrollY: CGFloat = 0
  var view = CGSize(width: 800, height: 600)
  var sheet = CGRect.zero
  var textX: CGFloat = 0
  var column: CGFloat = 600
  var height: CGFloat = 0          // whole document
  var textEnd: CGFloat = 0         // bottom of the last line
  var caret = CGRect.zero
  var rtl = false
  /// Height of the find bar while it is open.
  var find: CGFloat = 0
  /// Goes up whenever text may have moved.
  var layout = 0
}

/// Owns the one text view, for the life of the app.
@MainActor final class EditorController: NSObject, NSTextStorageDelegate, NSTextViewDelegate {
  let geometry = EditorGeometry()
  let scroll = DraftScrollView()
  let view: DraftTextView
  let undo = UndoManager()
  let finder = Finder()
  private let storage = NSTextStorage(), layout = DraftLayoutManager()
  private(set) var paper: Paper, kind: WorkKind = .story
  private(set) var spec: TextSpec
  private var styler: Styler
  private var scale = 1.0, face = "", loading = false
  private var sheetTop: CGFloat = 0
  /// Room at the top for the toolbar and the page's ruler.
  var topInset: CGFloat = 60 { didSet { if topInset != oldValue { arrange(scroll.contentView.bounds.size) } } }

  var onEdit: ((_ range: NSRange, _ delta: Int) -> Void)?
  var onSelect: (() -> Void)?
  var onScroll: (() -> Void)?
  var onReturn: (() -> Void)?
  var onMeasure: (() -> Void)?

  init(paper: Paper, scale: Double, face: String) {
    self.paper = paper; self.scale = scale; self.face = face
    spec = paper.text(kind: .story, scale: scale, face: face); styler = Styler(spec: spec, kind: .story)
    let c = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
    storage.addLayoutManager(layout); layout.addTextContainer(c)
    view = DraftTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), textContainer: c)
    super.init()
    storage.delegate = self; view.delegate = self
    view.furnish()
    scroll.documentView = view; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
    scroll.drawsBackground = false; scroll.automaticallyAdjustsContentInsets = false;
    scroll.contentView.postsBoundsChangedNotifications = true
    scroll.arrange = { [weak self] s in self?.arrange(s) }
    finder.editor = self; view.onFind = { [weak self] in self?.finder.act($0) }
    NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: nil) { [weak self] _ in
      MainActor.assumeIsolated { guard let self else { return }; let y = self.scroll.contentView.bounds.minY; if self.geometry.scrollY != y { self.geometry.scrollY = y; self.onScroll?() } }
    }
    layout.onLaidOut = { [weak self] in DispatchQueue.main.async { MainActor.assumeIsolated { self?.measure() } } }
    view.keepInView = { [weak self] r in self?.reveal(r) ?? false }
    respec()
  }

  var text: String { storage.string }
  var length: Int { storage.length }
  var ns: NSString { storage.mutableString }

  // MARK: Loading and dressing

  func load(_ text: String, kind: WorkKind, caret: Int?) {
    loading = true; finder.close(focus: false)
    self.kind = kind
    _ = Fonts.read(text)
    respec(restyle: false)
    storage.setAttributedString(NSAttributedString(string: text, attributes: styler.typing))
    storage.beginEditing(); styler.style(storage, NSRange(location: 0, length: storage.length)); storage.endEditing()
    loading = false
    undo.removeAllActions()
    view.marks = []
    view.typingAttributes = styler.typing
    direction()
    arrange(scroll.contentView.bounds.size)
    let at = min(max(0, caret ?? storage.length), storage.length)
    view.setSelectedRange(NSRange(location: at, length: 0))
    layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: at))
    measure(); refocus(); center(at)
    settling = scroll.window == nil ? .distantFuture : Date().addingTimeInterval(0.7)
  }
  func undoManager(for view: NSTextView) -> UndoManager? { undo }

  /// Turns to another page, or changes text size or face. The caret, the place in the text and undo stay as they were.
  func dress(paper: Paper, scale: Double, face: String) {
    guard paper != self.paper || scale != self.scale || face != self.face else { return }
    let top = firstVisible(), dy = scroll.contentView.bounds.minY - lineTop(top), atEnd = view.selectedRange().location == length
    self.paper = paper; self.scale = scale; self.face = face
    respec()
    arrange(scroll.contentView.bounds.size)
    layout.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(length, top + 1)))
    measure()
    if atEnd || paper == .typewriter { center(view.selectedRange().location) } else { scrollTo(lineTop(top) + dy) }
  }
  private func respec(restyle: Bool = true) {
    spec = paper.text(kind: kind, scale: scale, face: face); styler = Styler(spec: spec, kind: kind)
    layout.line = spec.line; layout.baseline = spec.baseline
    layout.unevenFace = paper == .typewriter ? "Courier" : nil
    view.spec = spec; view.paper = paper
    if restyle, storage.length > 0 { loading = true; storage.beginEditing(); styler.style(storage, NSRange(location: 0, length: storage.length)); storage.endEditing(); loading = false }
    view.typingAttributes = styler.typing
    view.needsDisplay = true
  }
  func paint(_ c: PageColors) {
    layout.colors = c
    layout.selection = (paper == .onebit ? c.ink : c.accent).mix(c.page, paper == .bluescreen ? 0.55 : 0.72)
    view.selectedTextAttributes = [.backgroundColor: layout.selection.ns]
    view.placeCaret(); view.needsDisplay = true
  }
  private var focusOn = false
  func focus(_ on: Bool) { focusOn = on; refocus() }
  private func refocus() {
    let f = focusOn ? ns.paragraphRange(for: view.selectedRange()) : nil
    if f != layout.focus { layout.focus = f; view.needsDisplay = true }
  }

  // MARK: Layout

  private func arrange(_ size: NSSize) {
    guard size.width > 80, size.height > 40 else { return }
    // When the window changes shape, the caret (or, if it is off screen, the first line in view) stays where the eye left it.
    let was = scroll.contentView.bounds.minY, moved = arranged != size
    var hold: (index: Int, y: CGFloat)?
    if moved, arranged != .zero, storage.length > 0, was > 1 {
      let at = view.selectedRange().location, c = view.caretRect(at: at)
      if c.minY >= was, c.maxY <= was + arranged.height { hold = (at, lineTop(at) - was) } else { let i = firstVisible(); hold = (i, lineTop(i) - was) }
    }
    let p = spec.pads, tight = size.width < spec.column + p.left + p.right + 40
    let left = tight && paper != .exercisebook ? max(28, p.left * 0.62) : p.left, right = tight ? max(20, p.right * 0.55) : p.right
    let col = max(220, min(spec.column, size.width - left - right - (tight ? 32 : 40))).rounded(.down)
    let w = col + left + right, x = ((size.width - w) / 2).rounded(.down)
    let a = geometry.rtl && paper == .exercisebook ? right : left
    let top: CGFloat = paper == .typewriter ? max(topInset, pin(size.height) - p.top) : topInset + 12 + geometry.find
    let bottom = paper == .typewriter ? size.height - pin(size.height) : max(120, size.height * 0.42)
    if view.textContainer!.size.width != col { view.textContainer!.size = NSSize(width: col, height: CGFloat.greatestFiniteMagnitude) }
    sheetTop = top
    if view.frame.width != size.width { view.setFrameSize(NSSize(width: size.width, height: view.frame.height)) }
    view.sheet = SheetFrame(sheet: CGRect(x: x, y: top, width: w, height: view.sheet.sheet.height), textX: x + a, textY: top + p.top, column: col, rtl: geometry.rtl)
    view.textContainerInset = NSSize(width: 0, height: (top + p.top + p.bottom + bottom) / 2)
    if geometry.view != size { geometry.view = size }
    arranged = size
    view.needsDisplay = true
    measure()
    guard moved else { return }
    if settling == .distantFuture { settling = Date().addingTimeInterval(1) }
    if Date() < settling || paper == .typewriter { center(view.selectedRange().location) } else if let h = hold { scrollTo(lineTop(h.index) - min(h.y, size.height * 0.6)) }
  }
  private var arranged = NSSize.zero, settling = Date.distantFuture   // until a piece has settled in its window, the caret is kept in the middle
  /// The fixed height of the typing line on the typewriter.
  /// The page begins below the find bar while it is open. Further down, the words stay where they are.
  func makeRoom(forFind h: CGFloat) {
    guard h != geometry.find else { return }
    let was = scroll.contentView.bounds.minY, d = paper == .typewriter ? 0 : h - geometry.find
    geometry.find = h; arrange(scroll.contentView.bounds.size)
    if was > 1 { scrollTo(was + d) }
  }
  func pin(_ h: CGFloat) -> CGFloat { (h * 0.6).rounded() }

  /// Reads positions back from the layout. Cheap: one line lookup, never a full pass.
  func measure() {
    let used = max(spec.line, layout.usedRect(for: view.textContainer!).maxY)
    let end = view.sheet.textY + used
    let least = paper == .typewriter ? spec.line * 2 : max(0, geometry.view.height - sheetTop - 40)
    let h = max(least, end + spec.pads.bottom - sheetTop)
    if view.sheet.sheet.height != h { view.sheet.sheet.size.height = h; view.needsDisplay = true }
    let caret = view.caretRect(at: view.selectedRange().location), g = geometry
    if g.sheet != view.sheet.sheet { g.sheet = view.sheet.sheet }
    if g.textX != view.sheet.textX { g.textX = view.sheet.textX }
    if g.column != view.sheet.column { g.column = view.sheet.column }
    if g.caret != caret { g.caret = caret }
    if g.textEnd != end { g.textEnd = end }
    if g.height != view.frame.height { g.height = view.frame.height }
    if g.scrollY != scroll.contentView.bounds.minY { g.scrollY = scroll.contentView.bounds.minY }
    g.layout += 1
    view.placeCaret()
    onMeasure?()
  }
  private func direction() {
    var rtl = false
    for u in storage.string.unicodeScalars.prefix(400) where u.properties.isAlphabetic { rtl = (0x0590...0x08FF).contains(u.value) || (0xFB1D...0xFEFC).contains(u.value); break }
    if rtl != geometry.rtl { geometry.rtl = rtl; arrange(scroll.contentView.bounds.size) }
  }

  /// Top of the line holding a character, in document coordinates. Estimated while a long draft is still being laid out.
  func lineTop(_ index: Int) -> CGFloat {
    let n = storage.length
    guard n > 0 else { return view.sheet.textY }
    let i = min(max(0, index), n - 1), ready = layout.firstUnlaidCharacterIndex()
    if i >= ready {
      let y = ready > 0 ? layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: ready - 1), effectiveRange: nil).maxY : 0
      let per = max(12, spec.column / max(5, spec.cell * 0.92))
      return view.sheet.textY + y + (CGFloat(i - ready) / per).rounded(.down) * spec.line * 1.15
    }
    return view.sheet.textY + layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: i), effectiveRange: nil).minY
  }
  func span(_ r: NSRange) -> (top: CGFloat, bottom: CGFloat) { (lineTop(r.location), lineTop(max(r.location, NSMaxRange(r) - 1)) + spec.line) }
  private func firstVisible() -> Int {
    guard storage.length > 0 else { return 0 }
    let p = NSPoint(x: 1, y: max(0, scroll.contentView.bounds.minY + topInset + 12 - view.sheet.textY))
    return layout.characterIndexForGlyph(at: layout.glyphIndex(for: p, in: view.textContainer!))
  }

  // MARK: Scrolling

  func scrollTo(_ y: CGFloat) {
    let c = scroll.contentView
    view.sizeToFit()
    c.scroll(to: NSPoint(x: 0, y: min(max(0, y), max(0, view.frame.height - c.bounds.height)).rounded())); scroll.reflectScrolledClipView(c)
  }
  func center(_ index: Int) {
    if paper == .typewriter { _ = reveal(NSRange(location: index, length: 0)); return }
    scrollTo(view.caretRect(at: index).midY - geometry.view.height * 0.5)
  }
  /// Lifts the last line clear of what floats at the bottom, if it is down there.
  func showEnd() {
    let c = view.caretRect(at: length), h = geometry.view.height, y = scroll.contentView.bounds.minY
    if paper != .typewriter, c.minY < y + h, c.maxY > y + h - 120 { scrollTo(c.maxY - h + 120) }
  }
  /// Typewriters keep the typing line at one height; other pages keep the caret clear of the toolbar and the controls below.
  private func reveal(_ r: NSRange) -> Bool {
    let c = view.caretRect(at: NSMaxRange(r)), h = geometry.view.height, y = scroll.contentView.bounds.minY
    if paper == .typewriter {
      let last = c.maxY >= geometry.textEnd - spec.line * 1.5
      scrollTo(c.minY - (last ? pin(h) : min(pin(h), h * 0.36)))
      return true
    }
    let top = topInset + 28 + geometry.find, bottom: CGFloat = 120
    if c.minY < y + top { scrollTo(c.minY - top - spec.line) } else if c.maxY > y + h - bottom { scrollTo(c.maxY - h + bottom) }
    return true
  }

  // MARK: Edits

  func textStorage(_ s: NSTextStorage, willProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
    guard mask.contains(.editedCharacters), !loading else { return }
    layout.typed = range                 // styling widens the edited range to whole paragraphs, so the words really changed are remembered first
    styler.style(s, styler.reach(range, in: s.mutableString))
  }
  func textStorage(_ s: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
    guard mask.contains(.editedCharacters), !loading else { return }
    let range = layout.typed ?? range
    let old = range.length - delta
    view.marks = view.marks.compactMap { m in
      guard let r = EditorController.shift(m.range, at: range.location, old: old, new: range.length) else { return nil }
      var n = m; n.range = r; return n
    }
    onEdit?(range, delta)
  }
  /// Where a range ends up after `old` characters at `at` became `new` characters. Nil when it is gone.
  static func shift(_ r: NSRange, at: Int, old: Int, new: Int) -> NSRange? {
    let d = new - old, end = NSMaxRange(r)
    if at >= end { return r }
    if at + old <= r.location { return NSRange(location: r.location + d, length: r.length) }
    if at >= r.location, at + old <= end { let l = r.length + d; return l > 0 ? NSRange(location: r.location, length: l) : nil }
    let a = at < r.location ? at + new : r.location, b = max(end, at + old) + d
    return b > a ? NSRange(location: a, length: b - a) : nil
  }
  func textDidChange(_ n: Notification) {
    if storage.length < 400 { direction() }
    view.typingAttributes = styler.typing
    measure()
  }
  func textViewDidChangeSelection(_ n: Notification) {
    guard !loading else { return }
    view.placeCaret(); refocus()
    let c = view.caretRect(at: view.selectedRange().location)
    if geometry.caret != c { geometry.caret = c }
    onSelect?()
  }
  func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool { if s == #selector(NSResponder.insertNewline(_:)) { onReturn?() }; return false }
  func textView(_ v: NSTextView, completions w: [String], forPartialWordRange r: NSRange, indexOfSelectedItem i: UnsafeMutablePointer<Int>?) -> [String] { [] }

  /// The only programmatic change to a draft: something the writer pressed a button for. Undoable like typing.
  @discardableResult func apply(_ replacement: String, over r: NSRange, name: String) -> Bool {
    guard NSMaxRange(r) <= storage.length, view.shouldChangeText(in: r, replacementString: replacement) else { return false }
    view.breakUndoCoalescing()
    storage.replaceCharacters(in: r, with: NSAttributedString(string: replacement, attributes: styler.typing))
    view.didChangeText()
    undo.setActionName(name)
    view.breakUndoCoalescing()
    return true
  }
}

/// Puts the shared text view on screen.
struct EditorHost: NSViewRepresentable {
  let editor: EditorController
  func makeNSView(context: Context) -> NSView {
    let v = NSView()
    editor.scroll.frame = v.bounds; editor.scroll.autoresizingMask = [.width, .height]
    v.addSubview(editor.scroll)
    return v
  }
  func updateNSView(_ v: NSView, context: Context) { if editor.scroll.superview !== v { editor.scroll.frame = v.bounds; v.addSubview(editor.scroll) } }
}
