import AppKit
import ATCore
import SwiftUI

/// The app's few springs. With Reduce Motion they become short fades.
@MainActor enum Motion {
  static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  /// How things arrive and leave: with Reduce Motion they only fade.
  static func enter(_ t: AnyTransition) -> AnyTransition { still ? .opacity : t.combined(with: .opacity) }
  static var quick: Animation { still ? .easeOut(duration: 0.12) : .snappy(duration: 0.28) }
  static var card: Animation { still ? .easeOut(duration: 0.12) : .spring(duration: 0.42, bounce: 0.18) }
  static var room: Animation { still ? .easeOut(duration: 0.15) : .spring(duration: 0.5, bounce: 0.08) }
}

// MARK: Controls agents and VoiceOver can name

struct ControlInfo: Identifiable { var id: String; var label: String; var shortcut: String }

/// Every control on screen right now, with the view it lives in.
@MainActor @Observable final class ControlRegistry {
  @ObservationIgnored private var live: [String: (info: ControlInfo, view: Weak)] = [:]
  final class Weak { weak var view: NSView?; init(_ v: NSView) { view = v } }
  func add(_ i: ControlInfo, _ v: NSView) { live[i.id] = (i, Weak(v)) }
  func remove(_ id: String, _ v: NSView) { if live[id]?.view.view === v { live[id] = nil } }
  /// Menu-only commands are listed too, so an agent knows the shortcut.
  static let menu: [ControlInfo] = [
    ControlInfo(id: "drawer.open", label: "All Writing", shortcut: "cmd+L"), ControlInfo(id: "drawer.new", label: "New", shortcut: "cmd+N"),
    ControlInfo(id: "side.strip", label: "Comic strip beside the page", shortcut: "opt+cmd+1"), ControlInfo(id: "side.story", label: "Story beside the page", shortcut: "opt+cmd+2"), ControlInfo(id: "side.voice", label: "Voice notes beside the page", shortcut: "opt+cmd+3"), ControlInfo(id: "voice.record", label: "Record a voice note", shortcut: "shift+cmd+R"),
    ControlInfo(id: "strip.toggle", label: "Show or hide the comic strip", shortcut: "cmd+\\"), ControlInfo(id: "strip.draw", label: "Draw this beat", shortcut: "shift+cmd+D"), ControlInfo(id: "word.lookup", label: "Look up the word at the caret", shortcut: "cmd+D"),
    ControlInfo(id: "view.focus", label: "Focus", shortcut: "shift+cmd+F"), ControlInfo(id: "view.agent", label: "Agent view", shortcut: "shift+cmd+A"),
    ControlInfo(id: "history.open", label: "History", shortcut: "opt+cmd+H"), ControlInfo(id: "sync.now", label: "Save and sync", shortcut: "cmd+S"),
  ]
  var list: [ControlInfo] {
    let shown = live.values.filter { $0.view.view?.window != nil }.map(\.info)
    return (shown + ControlRegistry.menu.filter { m in !shown.contains { $0.id == m.id } }).sorted { $0.id < $1.id }
  }
  /// Where each visible control is, in the window's flipped coordinates.
  func places(in window: NSWindow) -> [(info: ControlInfo, rect: CGRect)] {
    let h = window.contentView?.superview?.bounds.height ?? window.frame.height
    return live.values.compactMap { c in
      guard let v = c.view.view, v.window === window, !v.isHiddenOrHasHiddenAncestor else { return nil }
      let r = v.convert(v.bounds, to: nil)
      return (c.info, CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height))
    }.sorted { $0.info.id < $1.info.id }
  }
}
private struct Probe: NSViewRepresentable {
  final class V: NSView {
    var info: ControlInfo?; weak var registry: ControlRegistry?
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if let i = info { if window != nil { registry?.add(i, self) } else { registry?.remove(i.id, self) } } }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
  }
  let info: ControlInfo, registry: ControlRegistry
  func makeNSView(context: Context) -> V { let v = V(); v.info = info; v.registry = registry; return v }
  func updateNSView(_ v: V, context: Context) { if v.info?.id != info.id, let o = v.info { registry.remove(o.id, v) }; v.info = info; if v.window != nil { registry.add(info, v) } }
}
private struct Named: ViewModifier {
  @Environment(AppModel.self) private var model
  @Environment(\.preview) private var preview
  let info: ControlInfo
  func body(content: Content) -> some View {
    if preview { content } else {
      content.accessibilityIdentifier(info.id).accessibilityLabel(info.label).background(Probe(info: info, registry: model.controls))
    }
  }
}
extension View {
  /// Sets the writer's own words to the side their script starts from.
  func reading(_ t: String) -> some View { let r = Styler.rtl(t); return multilineTextAlignment(r ? .trailing : .leading).frame(maxWidth: .infinity, alignment: r ? .trailing : .leading) }
  /// Gives a control the id agents use, a spoken label, and a place in the agent view.
  func control(_ id: String, _ label: String, _ shortcut: String = "") -> some View { modifier(Named(info: ControlInfo(id: id, label: label, shortcut: shortcut))) }
}
extension Image {
  /// A split button in the toolbar reads out its picture's own description, whatever label SwiftUI is given.
  static func named(_ symbol: String, _ words: String) -> Image { NSImage(systemSymbolName: symbol, accessibilityDescription: words).map { Image(nsImage: $0) } ?? Image(systemName: symbol) }
}
private struct PreviewKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues { var preview: Bool { get { self[PreviewKey.self] } set { self[PreviewKey.self] = newValue } } }

/// High-contrast labels with each control's id, for agents that work from the picture.
struct AgentLabels: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.25)) { _ in
      GeometryReader { g in
        if let w = model.window {
          ForEach(model.controls.places(in: w), id: \.info.id) { c in
            // Labels of toolbar buttons hang below the bar; all others sit on the control's upper edge.
            let bar = c.rect.midY < 54
            Text(c.info.id).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(.black).lineLimit(1).fixedSize()
              .padding(.horizontal, 4).padding(.vertical, 1).background(Color.yellow).overlay(Rectangle().stroke(.black, lineWidth: 1))
              .rotationEffect(bar ? .degrees(28) : .zero, anchor: .topLeading)
              .frame(width: 0, height: 0, alignment: .topLeading)
              .offset(x: min(max(2, c.rect.minX), g.size.width - 90), y: bar ? 50 : max(2, c.rect.minY - 9))
          }
        }
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

// MARK: Glass, or the closest thing the system has

extension View {
  /// Liquid Glass on macOS 26, a system material before that. Only for controls that float over the writing.
  @ViewBuilder func floating<S: InsettableShape>(_ shape: S, interactive: Bool = false) -> some View {
    if #available(macOS 26.0, *) {
      glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
    } else {
      background(.regularMaterial, in: shape).overlay(shape.strokeBorder(.separator, lineWidth: 0.5)).shadow(color: .black.opacity(0.14), radius: 14, y: 5)
    }
  }
  @ViewBuilder func bareToolbar() -> some View { if #available(macOS 15.0, *) { toolbar(removing: .title).toolbarBackgroundVisibility(.hidden, for: .windowToolbar) } else { toolbarBackground(.hidden, for: .windowToolbar) } }
  @ViewBuilder func mainButton() -> some View { if #available(macOS 26.0, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) } }
  @ViewBuilder func quietButton() -> some View { if #available(macOS 26.0, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) } }
}
/// A word or symbol inside floating glass: no second layer of glass, only a soft highlight under the pointer.
struct InGlass: ButtonStyle {
  var pad: CGFloat = 10
  @State private var over = false
  func makeBody(configuration c: Configuration) -> some View {
    c.label.padding(.horizontal, pad).frame(minHeight: 28).contentShape(Capsule())
      .background(Capsule().fill(.primary.opacity(c.isPressed ? 0.16 : over ? 0.08 : 0)))
      .onHover { over = $0 }
  }
}

// MARK: Pictures of our own window

@MainActor enum Snap {
  static func view(_ v: NSView) -> NSImage? {
    guard v.bounds.width > 1, let r = draw(v) else { return nil }
    let i = NSImage(size: v.bounds.size); i.addRepresentation(r); return i
  }
  /// Glass and live blurs come out blank when a view draws itself, so for the length of the drawing they are swapped for
  /// plain fills, and the lettering that glass tints is given its plain colour. It all happens within one turn of the run
  /// loop and is put back before anything reaches the screen.
  private static func draw(_ v: NSView) -> NSBitmapImageRep? {
    guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
    let dark = v.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    let fill = CGColor(gray: dark ? 0.21 : 0.985, alpha: 1), ink = CGColor(gray: dark ? 1 : 0, alpha: 0.86)
    CATransaction.begin(); CATransaction.setDisableActions(true)
    var hidden: [CALayer] = [], added: [CALayer] = []
    func filters(_ l: CALayer) -> String { (l.filters ?? []).map { String(describing: $0) }.joined() }
    func stand(_ l: CALayer, in p: CALayer, under: Bool, _ dress: (CALayer) -> Void) {
      let n = CALayer(); n.frame = p.convert(l.bounds, from: l); dress(n)
      if under { p.insertSublayer(n, at: 0) } else { p.insertSublayer(n, above: l) }
      added.append(n)
    }
    // A covered window may pick white lettering for its toolbar, which would vanish on the plain fill: give the glyphs that sit on glass their ink too.
    var platters: [NSRect] = []
    func look(_ x: NSView) { if String(describing: type(of: x)) == "NSToolbarPlatterView" { platters.append(x.convert(x.bounds, to: nil)) }; x.subviews.forEach(look) }
    look(v)
    let quiet = CGColor(gray: dark ? 1 : 0, alpha: v.window?.isMainWindow == true ? 0.86 : 0.45)
    func walk(_ l: CALayer, _ onGlass: Bool = false) {
      if l.isHidden || l.opacity == 0 { return }
      var onGlass = onGlass
      if let x = l.delegate as? NSView, String(describing: type(of: x)) == "NSToolbarItemViewer" { let f = x.convert(x.bounds, to: nil); onGlass = platters.contains { $0.minX - 6 <= f.midX && f.midX <= $0.maxX + 6 } }
      let name = String(describing: type(of: l)), f = filters(l)
      if name.contains("Backdrop") || name.contains("Portal") {
        if f.contains("glass"), var p = l.superlayer {
          // The lettering lies beside the glass in the tree, so the fill goes under both.
          while !String(describing: type(of: p)).hasPrefix("SDF"), let q = p.superlayer { p = q }
          for e in l.sublayers?.first?.sublayers?.first?.sublayers ?? l.sublayers?.first?.sublayers ?? [] where e.bounds.width > 1 {
            stand(e, in: p, under: true) { $0.backgroundColor = fill; $0.cornerRadius = min(22, e.bounds.height / 2); $0.borderWidth = 0.5; $0.borderColor = CGColor(gray: dark ? 1 : 0, alpha: 0.14) }
          }
        }
        l.isHidden = true; hidden.append(l); return
      }
      let glyph = onGlass && !(l.delegate is NSView) && l.contents != nil
      if f.contains("vibrant") || glyph {
        if l.contents != nil, let p = l.superlayer {
          stand(l, in: p, under: false) { n in
            let m = CALayer(); m.frame = CGRect(origin: .zero, size: l.bounds.size); m.contents = l.contents; m.contentsScale = l.contentsScale; m.contentsGravity = l.contentsGravity; m.contentsRect = l.contentsRect; m.isGeometryFlipped = l.isGeometryFlipped
            n.backgroundColor = glyph ? quiet : ink; n.mask = m; n.opacity = l.opacity
          }
        }
        l.isHidden = true; hidden.append(l); return
      }
      l.sublayers?.forEach { walk($0, onGlass) }
    }
    if let l = v.layer { walk(l) }
    v.cacheDisplay(in: v.bounds, to: r)
    added.forEach { $0.removeFromSuperlayer() }; hidden.forEach { $0.isHidden = false }
    CATransaction.commit()
    return r
  }
  /// The window with its sheets and popovers, drawn by the app itself. Needs no screen recording permission.
  static func window(_ w: NSWindow) -> Data? {
    let all = [w] + (w.childWindows ?? []) + (w.attachedSheet.map { [$0] + ($0.childWindows ?? []) } ?? [])
    let scale = w.backingScaleFactor, f = w.frame
    guard let c = CGContext(data: nil, width: Int(f.width * scale), height: Int(f.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    c.scaleBy(x: scale, y: scale)
    for x in all where x.isVisible {
      guard let v = x.contentView?.superview ?? x.contentView, let r = draw(v) else { continue }
      if let i = r.cgImage {
        if x !== w { c.setFillColor(gray: 0, alpha: 0.18); if x === w.attachedSheet { c.fill(CGRect(origin: .zero, size: f.size)) }; c.setFillColor(NSColor.windowBackgroundColor.cgColor); c.fill(CGRect(x: x.frame.minX - f.minX, y: x.frame.minY - f.minY, width: x.frame.width, height: x.frame.height)) }
        c.draw(i, in: CGRect(x: x.frame.minX - f.minX, y: x.frame.minY - f.minY, width: x.frame.width, height: x.frame.height))
      }
    }
    return c.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
  }
}

/// The toolbar itself steps back while words arrive. The window's own buttons stay where they are.
@MainActor enum Chrome {
  static func recede(_ away: Bool, in w: NSWindow?) {
    guard let bar = w?.standardWindowButton(.closeButton)?.superview.flatMap({ find($0) ?? $0.superview.flatMap(find) }) else { return }
    NSAnimationContext.runAnimationGroup { $0.duration = away ? 0.5 : 0.2; bar.animator().alphaValue = away ? 0 : 1 }
  }
  private static func find(_ v: NSView) -> NSView? {
    if String(describing: type(of: v)) == "NSToolbarView" { return v }
    for s in v.subviews { if let f = find(s) { return f } }
    return nil
  }
}

extension View {
  /// Lines set large sit closer together than the app's typeface does by itself.
  @ViewBuilder func large(_ size: CGFloat, _ paper: Paper) -> some View {
    if paper != .office { lineSpacing(size * 0.12) } else if #available(macOS 26.0, *) { lineHeight(.multiple(factor: 1.18)) } else { self }
  }
}
