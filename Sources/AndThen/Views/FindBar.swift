import AppKit
import SwiftUI

/// Finding and replacing in the draft. Capitals, accents and full-width letters make no difference.
@MainActor @Observable final class Finder {
  @ObservationIgnored weak var editor: EditorController?
  private(set) var isOpen = false
  var replacing = false { didSet { size() } }
  var text = "" { didSet { if text != oldValue { count(); if isOpen, !text.isEmpty { go(from: editor?.view.selectedRange().location ?? 0) } } } }
  var with = ""
  private(set) var found: [NSRange] = []
  private(set) var at: Int?
  /// Goes up each time the field should take the cursor.
  private(set) var asked = 0

  /// A Find menu item by its tag, or nil to close.
  func act(_ tag: Int?) {
    guard let tag else { close(); return }
    switch tag {
    case 1: open(replacing)
    case 12: open(true)
    case 2: if text.isEmpty { shared() }; next()
    case 3: if text.isEmpty { shared() }; previous()
    case 7: if let v = editor?.view, v.selectedRange().length > 0 { let r = v.selectedRange(); text = (v.string as NSString).substring(with: r); share(); count(); mark() }
    default: break
    }
  }
  private func open(_ both: Bool) { if text.isEmpty { shared() }; isOpen = true; replacing = both; asked += 1; count(); mark() }
  func close(focus: Bool = true) {
    guard isOpen else { return }
    isOpen = false; size()
    if focus { returning = true }
  }
  @ObservationIgnored private var returning = false
  /// The bar has left the window: the cursor goes back to the page.
  func left() {
    guard returning, !isOpen, let v = editor?.view else { return }
    returning = false; v.window?.makeFirstResponder(v)
  }
  private func size() { editor?.makeRoom(forFind: isOpen ? (replacing ? 74 : 44) : 0) }

  // The words looked for are shared with other apps, as everywhere on the Mac.
  private func share() { let b = NSPasteboard(name: .find); b.clearContents(); b.setString(text, forType: .string) }
  private func shared() { if let t = NSPasteboard(name: .find).string(forType: .string), t.count < 200, !t.contains("\n") { text = t } }

  func count() {
    found = []; at = nil
    guard let s = editor?.ns, !text.isEmpty else { return }
    var r = NSRange(location: 0, length: s.length)
    while r.length > 0 {
      let m = s.range(of: text, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], range: r)
      if m.location == NSNotFound || m.length == 0 { break }
      found.append(m); r = NSRange(location: NSMaxRange(m), length: s.length - NSMaxRange(m))
    }
  }
  private func mark() { let s = editor?.view.selectedRange(); at = found.firstIndex { $0 == s } }
  private func go(from place: Int) { show(found.firstIndex { $0.location >= place } ?? 0) }
  func next() { count(); share(); if let r = editor?.view.selectedRange() { go(from: r.length > 0 ? NSMaxRange(r) : r.location) } }
  func previous() { count(); share(); if let r = editor?.view.selectedRange() { show(found.lastIndex { NSMaxRange($0) <= r.location } ?? found.count - 1) } }
  private func show(_ i: Int) {
    guard let v = editor?.view, found.indices.contains(i) else { if !text.isEmpty { NSSound.beep() }; return }
    at = i; v.setSelectedRange(found[i]); v.scrollRangeToVisible(found[i])
    NSAccessibility.post(element: v, notification: .selectedTextChanged)
  }

  private func put(_ r: NSRange) {
    guard let v = editor?.view, v.shouldChangeText(in: r, replacementString: with) else { return }
    v.textStorage?.replaceCharacters(in: r, with: with); v.didChangeText()
  }
  func replace() {
    count(); mark()
    guard let v = editor?.view, let i = at else { next(); return }
    let r = found[i]
    v.breakUndoCoalescing(); put(r); v.breakUndoCoalescing()
    v.setSelectedRange(NSRange(location: r.location + (with as NSString).length, length: 0)); next()
  }
  func replaceAll() {
    count()
    guard let v = editor?.view, !found.isEmpty, let undo = editor?.undo else { NSSound.beep(); return }
    v.breakUndoCoalescing(); undo.beginUndoGrouping()
    for r in found.reversed() { put(r) }
    undo.setActionName("Replace All"); undo.endUndoGrouping(); v.breakUndoCoalescing(); count(); mark()
  }
}

/// Lies over the top of the page, just under the toolbar, as wide as the sheet.
struct FindBar: View {
  @Environment(AppModel.self) private var model
  @Bindable var finder: Finder
  @FocusState private var field: Int?
  var body: some View {
    let g = model.editor.geometry
    if finder.isOpen {
      VStack(spacing: 6) {
        HStack(spacing: 8) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
          TextField("Find", text: $finder.text).textFieldStyle(.plain).focused($field, equals: 1).onSubmit { NSEvent.modifierFlags.contains(.shift) ? finder.previous() : finder.next(); field = 1 }.accessibilityLabel("Find").accessibilityIdentifier("find.text")
          if !finder.text.isEmpty { Text(said).font(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize().accessibilityIdentifier("find.count") }
          HStack(spacing: 2) {
            Button { finder.previous() } label: { Image(systemName: "chevron.left") }.help("Find Previous").accessibilityLabel("Find Previous").accessibilityIdentifier("find.previous")
            Button { finder.next() } label: { Image(systemName: "chevron.right") }.help("Find Next").accessibilityLabel("Find Next").accessibilityIdentifier("find.next")
          }.disabled(finder.found.isEmpty)
          Toggle("Replace", isOn: $finder.replacing).toggleStyle(.checkbox).fixedSize().accessibilityIdentifier("find.replacing")
          Button("Done") { finder.close() }.accessibilityIdentifier("find.done")
        }.frame(height: 24)
        if finder.replacing {
          HStack(spacing: 8) {
            Image(systemName: "pencil").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Replace With", text: $finder.with).textFieldStyle(.plain).focused($field, equals: 2).onSubmit { finder.replace(); field = 2 }.accessibilityLabel("Replace With").accessibilityIdentifier("find.with")
            Group {
              Button("Replace") { finder.replace() }.accessibilityIdentifier("find.replace")
              Button("All") { finder.replaceAll() }.help("Replace All").accessibilityLabel("Replace All").accessibilityIdentifier("find.all")
            }.disabled(finder.found.isEmpty)
          }.frame(height: 24)
        }
      }
      .padding(.horizontal, 12).padding(.vertical, 8).frame(width: max(380, g.sheet.width - 16))
      .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.14), lineWidth: 0.5)).shadow(color: .black.opacity(0.16), radius: 8, y: 3)
      .offset(x: g.sheet.minX + 8, y: 56).onExitCommand { finder.close() }
      .background { Button("") { finder.close() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
      .onAppear { field = 1 }.onDisappear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { MainActor.assumeIsolated { finder.left() } } }.onChange(of: finder.asked) { field = 1 }
      .accessibilityElement(children: .contain).accessibilityLabel("Find")
    }
  }
  private var said: String { finder.found.isEmpty ? "Not found" : finder.at.map { "\($0 + 1) of \(finder.found.count)" } ?? "\(finder.found.count) found" }
}
