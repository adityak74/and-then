import AppKit
import ATCore

/// A coloured underline or highlight on some of the writer's words.
struct Mark: Equatable {
  /// A note is a faint pencil line until it is opened, so it never looks like a correction.
  enum Style { case underline, highlight, pencil }
  var id: String
  var range: NSRange
  var color: RGB
  var style: Style = .underline
}

/// The writer's text view. It never completes, predicts or rewrites; the only things that change the text are the writer's own hands.
final class DraftTextView: NSTextView {
  var marks: [Mark] = [] { didSet { if marks != oldValue { needsDisplay = true } } }
  var spec: TextSpec!
  var paper: Paper = .office
  var sheet = SheetFrame(sheet: .zero, textX: 0, textY: 0, column: 1)
  var draft: DraftLayoutManager { layoutManager as! DraftLayoutManager }
  let caret = CaretView()
  var onEscape: (() -> Bool)?
  /// The tag of a Find menu item, or nil to close.
  var onFind: ((Int?) -> Void)?
  var onFiles: (([URL]) -> Bool)?
  var keepInView: ((NSRange) -> Bool)?

  override var textContainerOrigin: NSPoint { NSPoint(x: sheet.textX, y: sheet.textY) }
  override var isOpaque: Bool { false }

  /// The page always starts at the top left of what scrolls.
  override func setFrameOrigin(_ p: NSPoint) { super.setFrameOrigin(.zero) }

  func furnish() {
    isRichText = false; importsGraphics = false; allowsUndo = true
    usesFindPanel = true
    isAutomaticQuoteSubstitutionEnabled = true
    isAutomaticDashSubstitutionEnabled = false; isAutomaticTextReplacementEnabled = false; isAutomaticSpellingCorrectionEnabled = false
    isAutomaticTextCompletionEnabled = false; isAutomaticLinkDetectionEnabled = false; isAutomaticDataDetectionEnabled = false
    isContinuousSpellCheckingEnabled = true; isGrammarCheckingEnabled = false; smartInsertDeleteEnabled = false
    inlinePredictionType = .no
    if #available(macOS 15.0, *) { writingToolsBehavior = .none; mathExpressionCompletionType = .no }
    drawsBackground = false; insertionPointColor = .clear
    isVerticallyResizable = true; isHorizontallyResizable = false; autoresizingMask = []
    minSize = .zero; maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
    textContainer?.lineFragmentPadding = 0; textContainer?.widthTracksTextView = false; textContainer?.heightTracksTextView = false
    setAccessibilityIdentifier("editor.text"); setAccessibilityLabel("Draft")
    addSubview(caret)
  }
  override func complete(_ sender: Any?) {}
  /// The app has a find bar of its own: the system's opens at the very top, behind the toolbar.
  override func performFindPanelAction(_ sender: Any?) { if let t = (sender as? NSMenuItem)?.tag { onFind?(t) } }
  override func cancelOperation(_ sender: Any?) { if onEscape?() != true { onFind?(nil) } }
  override func scrollRangeToVisible(_ range: NSRange) { if keepInView?(range) != true { super.scrollRangeToVisible(range) } }
  override func becomeFirstResponder() -> Bool { let r = super.becomeFirstResponder(); if r { caret.active = true }; return r }
  override func resignFirstResponder() -> Bool { let r = super.resignFirstResponder(); if r { caret.active = false }; return r }
  override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {}

  private func files(_ s: NSDraggingInfo) -> [URL] { s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
  override var acceptableDragTypes: [NSPasteboard.PasteboardType] { super.acceptableDragTypes + [.fileURL] }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { files(s).isEmpty ? super.draggingEntered(s) : .copy }
  override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { files(s).isEmpty ? super.draggingUpdated(s) : .copy }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
    let u = files(s)
    return u.isEmpty ? super.performDragOperation(s) : onFiles?(u) ?? false
  }

  override func draw(_ dirty: NSRect) {
    guard let ctx = NSGraphicsContext.current?.cgContext, spec != nil else { return }
    Surface.draw(paper, spec: spec, colors: draft.colors, frame: sheet, dirty: dirty, scale: window?.backingScaleFactor ?? 2, in: ctx)
    paint(.highlight, dirty)
    super.draw(dirty)
    paint(.pencil, dirty)
    paint(.underline, dirty)
  }
  private func paint(_ style: Mark.Style, _ dirty: NSRect) {
    guard let lm = layoutManager, let tc = textContainer, marks.contains(where: { $0.style == style }) else { return }
    let o = textContainerOrigin
    let seen = lm.characterRange(forGlyphRange: lm.glyphRange(forBoundingRectWithoutAdditionalLayout: dirty.offsetBy(dx: -o.x, dy: -o.y), in: tc), actualGlyphRange: nil)
    for m in marks where m.style == style {
      let r = NSIntersectionRange(m.range, seen)
      guard r.length > 0 else { continue }
      let g = lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil)
      lm.enumerateEnclosingRects(forGlyphRange: g, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: tc) { rect, _ in
        let q = rect.offsetBy(dx: o.x, dy: o.y)
        if style == .pencil {
          m.color.ns.withAlphaComponent(0.35).setFill()
          NSRect(x: q.minX, y: q.minY + self.draft.baseline + 4, width: q.width, height: 1).fill()
        } else if style == .underline {
          m.color.ns.setFill()
          NSRect(x: q.minX, y: q.minY + self.draft.baseline + 3, width: q.width, height: 2).fill()
        } else {
          m.color.ns.withAlphaComponent(0.2).setFill()
          NSBezierPath(roundedRect: NSRect(x: q.minX - 2, y: q.minY + 2, width: q.width + 4, height: q.height - 3), xRadius: 4, yRadius: 4).fill()
        }
      }
    }
  }

  /// Where the caret stands for a character index, in this view's coordinates.
  func caretRect(at index: Int) -> NSRect {
    guard let lm = layoutManager, let tc = textContainer, let s = textStorage else { return .zero }
    let o = textContainerOrigin, L = draft.line, n = s.length, i = min(index, n)
    if n == 0 { return NSRect(x: o.x + (sheet.rtl ? sheet.column : 0), y: o.y, width: 2, height: L) }
    if i == n, s.mutableString.character(at: n - 1) == 10 {
      lm.ensureLayout(for: tc)
      let e = lm.extraLineFragmentRect
      return NSRect(x: o.x + (sheet.rtl ? sheet.column : 0), y: o.y + e.minY, width: 2, height: L)
    }
    var count = 0
    if let p = lm.rectArray(forCharacterRange: NSRange(location: i, length: 0), withinSelectedCharacterRange: NSRange(location: NSNotFound, length: 0), in: tc, rectCount: &count), count > 0 {
      return NSRect(x: o.x + p[0].minX, y: o.y + p[0].minY, width: 2, height: L)
    }
    return NSRect(x: o.x, y: o.y, width: 2, height: L)
  }
  func placeCaret() {
    guard spec != nil else { return }
    let sel = selectedRange()
    caret.isHidden = sel.length > 0 || !isEditable
    let r = caretRect(at: sel.location), b = draft.baseline
    if paper == .bluescreen {
      caret.frame = NSRect(x: r.minX, y: r.minY + 2, width: spec.cell, height: r.height - 4)
    } else {
      let up = min(b - 1, spec.font.capHeight * 1.32), down = spec.font.capHeight * 0.3
      caret.frame = NSRect(x: r.minX - 1, y: r.minY + b - up, width: 2, height: up + down)
    }
    caret.color = paper == .bluescreen || paper == .onebit ? draft.colors.ink : draft.colors.accent
    caret.block = paper == .bluescreen
    caret.settle()
  }
}

/// The caret, drawn by the page: a fine line, or a block on the blue screen. Solid while typing, then it breathes.
final class CaretView: NSView {
  var color = RGB.black { didSet { if color != oldValue { paint() } } }
  var block = false { didSet { if block != oldValue { paint() } } }
  var active = false { didSet { settle() } }
  override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; paint() }
  required init?(coder: NSCoder) { fatalError() }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override var isFlipped: Bool { true }
  override var wantsUpdateLayer: Bool { true }
  override func updateLayer() { paint() }
  private func paint() { layer?.backgroundColor = color.ns.withAlphaComponent(block ? 0.72 : 1).cgColor; layer?.cornerRadius = block ? 0 : 1 }
  func settle() {
    layer?.removeAnimation(forKey: "blink")
    layer?.opacity = active ? 1 : 0.35
    guard active else { return }
    let a = CAKeyframeAnimation(keyPath: "opacity")
    if block { a.values = [1, 0]; a.keyTimes = [0, 0.5, 1]; a.calculationMode = .discrete } else { a.values = [1, 1, 0, 0, 1]; a.keyTimes = [0, 0.5, 0.62, 0.88, 1] }
    a.duration = 1.1; a.repeatCount = .infinity; a.beginTime = CACurrentMediaTime() + 0.45
    layer?.add(a, forKey: "blink")
  }
}

/// Reports its size whenever it is laid out, so the sheet can be placed inside it.
final class DraftScrollView: NSScrollView {
  var arrange: ((NSSize) -> Void)?
  override var scrollerStyle: NSScroller.Style { get { .overlay } set { super.scrollerStyle = .overlay } }
  override func tile() { super.tile(); arrange?(contentView.bounds.size) }
}
