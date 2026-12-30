import ATCore
import SwiftUI

/// The comic beside the text. Follows the scroll position; never scrolls on its own unless the text has nowhere left to go.
struct StripView: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  @State private var over = false
  @State private var monitor: Any?
  var body: some View {
    let s = model.strip
    GeometryReader { g in
      let y = s.offset
      ZStack(alignment: .topLeading) {
        Color.clear
        ForEach(s.slots.filter { $0.stripY + $0.height / 2 > y - 200 && $0.stripY - $0.height / 2 < y + g.size.height + 200 }) { slot in
          SlotView(slot: slot)
            .frame(width: s.width, height: slot.height, alignment: .top)
            .offset(y: slot.stripY - slot.height / 2 - y)
            .transition(.opacity)
        }
      }.animation(Motion.still ? nil : Motion.room, value: s.active?.id)
    }
    .frame(width: s.width)
    .onHover { over = $0 }
    .onAppear {
      monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
        MainActor.assumeIsolated {
          guard over, e.window === model.window, model.showing == nil else { return e }
          let g = model.editor.geometry, most = g.height - g.view.height, d = -e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 12)
          if d < 0 ? g.scrollY > 0.5 && model.strip.nudge <= 0 : g.scrollY < most - 0.5 && model.strip.nudge >= 0 { model.editor.scroll.scrollWheel(with: e) } else { _ = model.strip.canNudge(d) }
          return nil
        }
      }
    }
    .onDisappear { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
    .accessibilityElement(children: .contain).accessibilityLabel("Comic strip")
  }
}

struct SlotView: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  let slot: Slot
  @State private var over = false
  var body: some View {
    let w = model.strip.width, h = model.strip.panelHeight
    switch slot.kind {
    case .panel(let p, let stale):
      VStack(alignment: .leading, spacing: 12) {
        ZStack(alignment: .bottom) {
          PanelView(panel: p, folder: model.store.panelFolder(of: model.project?.id ?? ""), width: w, height: h)
          if over || stale {
            HStack(spacing: 6) {
              if let b = slot.beat.flatMap({ i in model.beats.first { $0.id == i } }) {
                Button { model.drawBeat(b) } label: { Label(stale ? "Text Changed. Redraw" : "Redraw", systemImage: "arrow.clockwise").font(.callout) }.quietButton().controlSize(.small)
                if over {
                  Menu {
                    Button("Try It in Other Styles") { model.tryStyles(b) }
                    Button("Go to This Passage") { model.editor.view.setSelectedRange(NSRange(location: NSMaxRange(b.range), length: 0)); model.editor.center(b.range.location); model.focusText() }
                    Divider()
                    Button("Remove Panel", role: .destructive) { model.removePanel(p.id) }
                  } label: { Image(systemName: "ellipsis") }.menuIndicator(.hidden).fixedSize().quietButton().controlSize(.small).accessibilityLabel("More")
                }
              }
            }.padding(10).transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.1))))
          }
        }
        Caption(text: slot.words)
      }
      .onHover { v in withAnimation(Motion.quick) { over = v } }
      .accessibilityElement(children: .contain).accessibilityLabel("Panel. \(p.alt) Caption: \(p.quote)\(stale ? " The text has changed since." : "")")
    case .drawing:
      VStack(alignment: .leading, spacing: 12) { DrawingView(seed: slot.words.hashValue).frame(width: w, height: h); Caption(text: slot.words).opacity(0.7) }
        .accessibilityElement(children: .ignore).accessibilityLabel("Drawing a panel for: \(slot.words)")
    case .end:
      Button { model.editor.view.setSelectedRange(NSRange(location: model.editor.length, length: 0)); model.editor.center(model.editor.length); model.focusText() } label: {
        LastFrame(project: model.project).frame(width: w, height: h).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel(model.project.flatMap { $0.finished ? "The end. \(Say.span($0.created, $0.ended))" : nil } ?? "And then? Go to the end of the text")
    }
  }
}
private struct Caption: View {
  @Environment(Palette.self) private var palette
  let text: String
  var body: some View {
    Text(text).font(palette.paper.voice(16)).foregroundStyle(palette.c.roomInk.color).lineLimit(3).reading(text).textSelection(.disabled)
  }
}
/// The empty frame that asks "And then?". When the piece is finished, a line is drawn all the way round it.
private struct LastFrame: View {
  @Environment(Palette.self) private var palette
  let project: Project?
  @State private var closed: CGFloat
  init(project: Project?) { self.project = project; _closed = State(initialValue: project?.finished == true ? 1 : 0) }
  var body: some View {
    let done = project?.finished == true, c = palette.c, paper = palette.paper
    ZStack {
      EmptyFrame(paper: paper, colors: c).opacity(1 - closed)
      RoundedRectangle(cornerRadius: paper == .onebit ? 0 : paper == .bluescreen ? 10 : paper == .exercisebook ? 3 : 6, style: .continuous).inset(by: 0.75).trim(from: 0, to: closed).stroke(c.roomInk.color.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
      // The old words go at once and the new ones wait until the strip has come to rest.
      let words = AnyTransition.asymmetric(insertion: .opacity.animation(.easeInOut(duration: 0.7).delay(Motion.still ? 0 : 0.7)), removal: .opacity.animation(.easeOut(duration: 0.1)))
      if done, let p = project {
        VStack(spacing: 10) {
          Text("The end.").font(paper.voice(28)).foregroundStyle(c.roomInk.color)
          Text(Say.span(p.created, p.ended)).font(paper.voice(14)).foregroundStyle(c.roomFaint.color).multilineTextAlignment(.center)
        }.padding(.horizontal, 20).transition(words)
      } else { Text("And then?").font(paper.voice(21)).foregroundStyle(c.roomFaint.color).transition(words) }
    }
    .onChange(of: done) { _, d in withAnimation(Motion.still ? nil : .easeInOut(duration: d ? 1.4 : 0.4)) { closed = d ? 1 : 0 } }
  }
}
struct EmptyFrame: View {
  let paper: Paper, colors: PageColors
  var body: some View {
    switch paper {
    case .onebit: Rectangle().strokeBorder(colors.roomInk.color, style: StrokeStyle(lineWidth: 1, dash: [1, 3]))
    case .bluescreen: RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(colors.roomFaint.color.opacity(0.55), lineWidth: 1)
    default: RoundedRectangle(cornerRadius: paper == .exercisebook ? 3 : 6, style: .continuous).strokeBorder(colors.roomFaint.color.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: paper == .exercisebook ? [6, 5] : []))
    }
  }
}

/// One panel in the page's own kind of frame. Its layers drift a little against each other under the pointer.
struct PanelView: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  @Environment(\.displayScale) private var scale
  let panel: Panel, folder: URL, width: CGFloat, height: CGFloat
  var framed = true
  @State private var lean = CGSize.zero
  @State private var over = false
  @State private var shown = 0
  var body: some View {
    let paper = palette.paper, bits = paper == .onebit, a = model.art.art(panel, folder: folder, width: width, scale: scale, bits: bits)
    ZStack {
      (RGB(hexString: panel.mood) ?? palette.c.roomFaint).mix(palette.dark ? .black : .white, 0.55).color
      if let a {
        if bits, !over, let b = a.bits {
          Image(decorative: b, scale: 1).interpolation(.none).resizable().frame(width: width, height: height)
          if palette.dark { Color.black.opacity(0.12) }
        } else {
          let n = a.layers.count
          ForEach(0..<n, id: \.self) { i in
            let d = n == 1 ? 0.5 : CGFloat(i) / CGFloat(n - 1)            // 0 far, 1 near
            Image(decorative: a.layers[i], scale: scale).resizable().interpolation(.high).frame(width: width, height: height)
              .scaleEffect(1 + (over ? 0.035 + 0.02 * d : 0) + (i == 0 ? 0.012 : 0))
              .offset(x: lean.width * (d * 16 - 5), y: lean.height * (d * 11 - 3))
              .opacity(i < shown ? 1 : 0)
          }
        }
      } else if model.art.failed.contains(where: { $0.hasPrefix(panel.id) }) { Text("This picture is missing").font(.callout).foregroundStyle(.secondary) }
    }
    .frame(width: width, height: height).clipShape(RoundedRectangle(cornerRadius: corner(paper), style: .continuous))
    .modifier(FrameLook(paper: paper, colors: palette.c, on: framed, small: width < 120))
    .onContinuousHover { h in
      switch h {
      case .active(let p): if !over { withAnimation(Motion.quick) { over = true } }; if !Motion.still { withAnimation(.interactiveSpring(duration: 0.3)) { lean = CGSize(width: 0.5 - p.x / width, height: 0.5 - p.y / height) } }
      case .ended: withAnimation(Motion.room) { over = false; lean = .zero }
      }
    }
    .task(id: a != nil) {
      // A new panel develops from the back forwards.
      guard let a, shown < a.layers.count else { return }
      let fresh = Date().timeIntervalSince(panel.created) < 20 && !Motion.still
      for i in 1...a.layers.count { if fresh { withAnimation(.easeInOut(duration: 0.8)) { shown = i }; try? await Task.sleep(nanoseconds: 380_000_000) } else { shown = i } }
    }
  }
  private func corner(_ p: Paper) -> CGFloat { switch p { case .office: return 6; case .bluescreen: return 10; case .exercisebook: return 2; case .typewriter: return 3; case .onebit: return 0 } }
}
/// How each page holds a picture: plain, taped in, glowing on glass, mounted with a white border, or a hairline.
private struct FrameLook: ViewModifier {
  let paper: Paper, colors: PageColors, on: Bool
  var small = false
  func body(content: Content) -> some View {
    if !on { content } else {
      switch paper {
      case .office: content.overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.black.opacity(0.12), lineWidth: 0.5)).shadow(color: .black.opacity(0.18), radius: 10, y: 4)
      case .exercisebook: content.shadow(color: .black.opacity(0.2), radius: 6, y: 3).overlay(alignment: .top) { if !small { Tape().offset(y: -9) } }
      case .bluescreen: content.overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(RGB(hex: 0x8FA0FF).color.opacity(0.5), lineWidth: 1)).shadow(color: .black.opacity(0.22), radius: 12, y: 5)
      case .typewriter: content.overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color(white: colors.isDark ? 0.74 : 1), lineWidth: small ? 2 : 5)).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.12), lineWidth: 0.5)).shadow(color: .black.opacity(0.22), radius: 8, y: 4)
      case .onebit: content.overlay(Rectangle().strokeBorder(colors.ink.color, lineWidth: 1))
      }
    }
  }
}
private struct Tape: View { var body: some View { Rectangle().fill(.white.opacity(0.55)).frame(width: 64, height: 20).overlay(Rectangle().strokeBorder(.black.opacity(0.06), lineWidth: 0.5)).rotationEffect(.degrees(-2)).shadow(color: .black.opacity(0.08), radius: 1, y: 1) } }
extension RGB { init?(hexString s: String) { guard s.hasPrefix("#"), let v = UInt32(s.dropFirst(), radix: 16) else { return nil }; self.init(hex: v) } }

/// A panel being drawn: a pencil lays in a horizon and then shading, slowly, never finishing before the picture is there.
struct DrawingView: View {
  @Environment(Palette.self) private var palette
  let seed: Int
  @State private var began = Date()
  var body: some View {
    let c = palette.c
    TimelineView(.animation(minimumInterval: 1 / 20, paused: Motion.still)) { t in
      let age = Motion.still ? 14 : t.date.timeIntervalSince(began)
      Canvas { x, size in
        var r = Seeded(UInt64(bitPattern: Int64(seed)))
        let ink = c.roomInk.color
        x.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4))
        x.fill(Path(CGRect(origin: .zero, size: size)), with: .color(c.room.mix(c.roomInk, 0.05).color))
        let horizon = size.height * r.next(0.42, 0.62)
        var strokes: [(Path, Double, CGFloat)] = []
        func line(_ a: CGPoint, _ b: CGPoint, _ o: Double, _ w: CGFloat) {
          var p = Path(); p.move(to: a); let j = CGFloat(r.next(-7, 7)); p.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2 + j, y: (a.y + b.y) / 2 + j)); strokes.append((p, o, w))
        }
        line(CGPoint(x: -4, y: horizon + 3), CGPoint(x: size.width + 4, y: horizon - 5), 0.6, 1.2)
        for _ in 0..<4 { line(CGPoint(x: size.width * r.next(0.3, 0.7), y: horizon), CGPoint(x: size.width * r.next(-0.3, 1.3), y: size.height + 6), 0.35, 0.9) }
        for _ in 0..<7 {
          // Patches of hatching, each a run of near-parallel strokes.
          let o = CGPoint(x: size.width * r.next(0.02, 0.7), y: size.height * r.next(0.05, 0.85)), n = Int(r.next(9, 17)), len = size.width * r.next(0.2, 0.42), lean = r.next(-0.9, -0.5)
          for k in 0..<n { let a = CGPoint(x: o.x + CGFloat(k) * 6, y: o.y + CGFloat(r.next(-5, 5))); line(a, CGPoint(x: a.x + len * cos(lean), y: a.y - len * sin(lean)), r.next(0.22, 0.5), 1) }
        }
        let done = Double(strokes.count) * (1 - exp(-age / 24))
        for (i, s) in strokes.enumerated() where Double(i) < done {
          let part = min(1, done - Double(i))
          x.stroke(s.0.trimmedPath(from: 0, to: part), with: .color(ink.opacity(s.1)), style: StrokeStyle(lineWidth: s.2, lineCap: .round))
          if part < 1, let e = s.0.trimmedPath(from: 0, to: max(0.01, part)).currentPoint { x.fill(Path(ellipseIn: CGRect(x: e.x - 2.5, y: e.y - 2.5, width: 5, height: 5)), with: .color(c.roomAccent.color)) }
        }
      }
    }.overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(c.roomFaint.color.opacity(0.4), lineWidth: 1))
  }
}
struct Seeded { var s: UInt64; init(_ v: UInt64) { s = v | 1 }; mutating func next(_ a: Double, _ b: Double) -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return a + (b - a) * Double(s % 10_000) / 10_000 } }
