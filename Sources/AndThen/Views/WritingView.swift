import ATCore
import ATStory
import SwiftUI

/// The room one writes in: a page, the strip beside it, and controls that step back while words arrive.
struct WritingView: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  var body: some View {
    GeometryReader { g in
      let strip = model.prefs.stripOn && !model.focusMode, w = min(300, max(196, (g.size.width * 0.23).rounded()))
      HStack(spacing: 0) {
        PageView().frame(maxWidth: .infinity, maxHeight: .infinity)
        if strip { InspectorView().transition(Motion.enter(.move(edge: .trailing))) }
      }
      .onChange(of: w, initial: true) { _, n in model.strip.width = n }
    }
    .toolbar { WritingToolbar() }
  }
}

/// What stands to the right of the page. With more than one side on offer, a segmented control chooses between them.
enum InspectorSide: String, CaseIterable {
  case strip, story, voice
  var label: String { switch self { case .strip: return "Strip"; case .story: return "Story"; case .voice: return "Voice" } }
  var menuTitle: String { switch self { case .strip: return "Comic Strip"; case .story: return "Story"; case .voice: return "Voice Notes" } }
}
private struct InspectorView: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  var body: some View {
    @Bindable var m = model
    let choice = model.prefs.step == .done
    Group {
      if model.side == .story, choice, let s = model.story {
        StoryView(model: s) { model.showWords($0) }.id(ObjectIdentifier(s)).overlay(alignment: .top) { LinearGradient(colors: [palette.c.room.color, palette.c.room.color.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 18).allowsHitTesting(false) }.padding(.top, 96).frame(width: 312).padding(.trailing, 12)
      } else if model.side == .voice, choice {
        VoiceList().padding(.top, 96).frame(width: 286).padding(.leading, 14).padding(.trailing, 24)
      } else {
        StripView().overlay(alignment: .top) { TopFade(height: choice ? 124 : 88).padding(.horizontal, -20) }.padding(.leading, 4).padding(.trailing, 32)
      }
    }
    .overlay(alignment: .top) {
      if choice {
        Picker("Beside the page", selection: $m.side) { ForEach(InspectorSide.allCases, id: \.self) { Text($0.label).tag($0) } }
          .pickerStyle(.segmented).labelsHidden().frame(width: 204).padding(.top, 60).padding(.trailing, model.side == .strip ? 28 : 12).accessibilityIdentifier("side.choose")
      }
    }
  }
}

/// Lets the page slip out of sight under the toolbar.
private struct TopFade: View {
  @Environment(Palette.self) private var palette
  var height: CGFloat = 88
  var body: some View {
    LinearGradient(stops: [.init(color: palette.c.room.color, location: 1 - (palette.paper == .bluescreen ? 12 : 39) / height), .init(color: palette.c.room.color.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
      .frame(height: height).allowsHitTesting(false)
  }
}

struct PageView: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  var body: some View {
    let paper = palette.paper
    ZStack(alignment: .topLeading) {
      EditorHost(editor: model.editor).opacity(model.turning == nil ? 1 : 0).accessibilitySortPriority(2)
      MarginMarks()
      if !model.focusMode, model.project?.finished != true { StickyLayer().transition(.opacity) }
      if paper == .typewriter, model.turning == nil { PlatenLayer() }
      Aside()
      TopFade(height: paper == .bluescreen ? 64 : 88)
      if paper.hasRuler { RulerLayer() }
      if let t = model.turning { TurnView(turn: t).id(t.id) }
      BottomFade().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
      CardLayer()
      FindBar(finder: model.editor.finder).accessibilitySortPriority(3)
      VStack(spacing: 8) {
        Spacer()
        if model.needs != nil { NeedsCard().transition(Motion.enter(.scale(scale: 0.95, anchor: .bottom))) }
        if let s = model.speaking { SpeakingBar(speaking: s).id(s.id) } else if model.leaving != nil { NextField() } else if model.project?.finished == true, model.asking == nil { if !model.focusMode { EndBar().opacity(model.typing ? 0 : 1).transition(.opacity) } } else if !model.focusMode, model.prefs.step == .done || model.prefs.step == .eyes { LensBar().opacity(model.typing && model.asking == nil ? 0 : 1) }
        if paper.hasStatusLine, !model.focusMode { StatusLine() } else { FootLine().frame(height: 22).padding(.bottom, 4) }
      }.frame(maxWidth: .infinity)
    }
    .clipped().accessibilityElement(children: .contain)   // VoiceOver reads the words first, then what floats over them.
  }
}
private struct BottomFade: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  var body: some View {
    LinearGradient(stops: [.init(color: palette.c.room.color.opacity(0), location: palette.paper == .bluescreen ? 0.56 : 0), .init(color: palette.c.room.color, location: palette.paper.hasStatusLine ? 0.68 : 0.9)], startPoint: .top, endPoint: .bottom)
      .frame(height: palette.paper.hasStatusLine ? 112 : 64).opacity(palette.paper == .typewriter ? 0 : 1).allowsHitTesting(false)
  }
}

private struct RulerLayer: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  var body: some View {
    let g = model.editor.geometry
    if g.sheet.width > 0 {
      Ruler(colors: palette.c, sheet: g.sheet.minX...g.sheet.maxX, text: g.textX...(g.textX + g.column), caret: g.caret.minX)
        .frame(height: 24).background(palette.c.room.color).offset(y: 52).opacity(model.focusMode ? 0 : 1).allowsHitTesting(false)
    }
  }
}
private struct PlatenLayer: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  var body: some View {
    let g = model.editor.geometry, spec = model.editor.spec, top = model.editor.pin(g.view.height) + spec.line + 8
    if g.sheet.width > 0 {
      VStack(spacing: 0) {
        Platen(colors: palette.c, sheet: g.sheet.minX...g.sheet.maxX, text: g.textX, cell: spec.cell, columns: Int(g.column / spec.cell), caret: g.caret.minX)
          .background(alignment: .bottom) { palette.c.room.color.frame(height: Platen.height - 28) }
        palette.c.room.color
      }.offset(y: top).allowsHitTesting(false)
    }
  }
}
/// Page, line and column at the foot of the page.
private struct StatusLine: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  var body: some View {
    let g = model.editor.geometry, spec = model.editor.spec
    let line = max(1, Int(((g.caret.minY - model.editor.view.sheet.textY) / spec.line).rounded()) + 1), column = max(1, Int(((g.caret.minX - g.textX) / spec.cell).rounded()) + 1)
    let mono = palette.paper == .bluescreen
    HStack(spacing: mono ? 24 : 16) {
      if mono { Text(model.project?.title ?? "").lineLimit(1) } else { Text("Page \((line - 1) / 40 + 1)") }
      Spacer(minLength: 8)
      Text("Line \(line)"); Text("Column \(column)")
    }.opacity(model.foot == nil && model.storyLine == nil ? 1 : 0).accessibilityElement(children: .combine)
    .overlay { FootLine() }
    .font(mono ? Font(Fonts.make("Menlo-Regular", 12)) : .caption).monospacedDigit().foregroundStyle(palette.c.roomFaint.color)
    .frame(width: max(0, g.sheet.width - 16)).frame(height: 22).padding(.bottom, 4)
    .offset(x: g.sheet.midX - g.view.width / 2)
  }
}

/// The one quiet line.
private struct FootLine: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  var body: some View {
    ZStack { if let w = model.foot { Text(w.text).font(.callout).foregroundStyle(palette.c.roomInk.color).lineLimit(1).minimumScaleFactor(0.8).id(w.id).transition(.opacity).accessibilityIdentifier("page.foot") } else if model.storyLine != nil, let s = model.story { StoryNotice(model: s) { model.show(.story) } } }
  }
}
/// Words that belong to the page but not to the draft: the first question, and the line left for next time.
private struct Aside: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  var body: some View {
    let g = model.editor.geometry, _ = g.layout, spec = model.editor.spec
    ZStack(alignment: g.rtl ? .topTrailing : .topLeading) {
      Color.clear
      if model.prefs.step == .question, model.editor.length == 0 {
        line("What happened today that you’d tell a friend?", y: g.caret.minY - g.scrollY - spec.line * 1.15)
      } else if let t = model.greeting, g.caret.maxY + spec.line >= g.textEnd {
        line("And then: \(t)", y: g.textEnd - g.scrollY + spec.line * 0.35)
      } else if model.project?.finished == true, model.editor.length > 0, !model.prefs.stripOn || model.focusMode || model.side != .strip {
        line("The end.", y: g.textEnd - g.scrollY + spec.line * 0.35)      // the frame that says so is out of sight
      }
    }.allowsHitTesting(false)
  }
  private func line(_ t: String, y: CGFloat) -> some View {
    let g = model.editor.geometry
    return Text(t).font(palette.paper.voice(17).italic()).foregroundStyle(palette.c.faint.color).lineLimit(2).frame(width: g.column, alignment: .leading).offset(x: g.textX, y: y).transition(.opacity)
  }
}
/// "And then?" on the way out. Return keeps the line and goes; Return on nothing just goes.
private struct NextField: View {
  @Environment(AppModel.self) private var model
  @State private var text = ""
  @FocusState private var focused: Bool
  var body: some View {
    HStack(spacing: 10) {
      TextField("And then? Leave a line for next time", text: $text).textFieldStyle(.plain).focused($focused).onSubmit { model.leaveLine(text) }.onExitCommand { _ = model.escape() }.accessibilityIdentifier("next.field")
      Button(text.isEmpty ? "Skip" : "Leave It") { model.leaveLine(text) }.buttonStyle(InGlass()).control("next.done", text.isEmpty ? "Go back without a line" : "Keep the line and go back")
    }.font(.body).padding(.leading, 18).padding(.trailing, 6).frame(width: 440, height: 40).floating(Capsule()).padding(.horizontal, 12)
      .onAppear { focused = true }
  }
}
/// A finished piece asks for nothing, except a name if it never got one.
private struct EndBar: View {
  @Environment(AppModel.self) private var model
  @State private var text = ""
  var body: some View {
    HStack(spacing: 10) {
      if model.untitled {
        TextField("What is it called?", text: $text).textFieldStyle(.plain).frame(width: 180).onSubmit { model.rename(text); model.focusText() }.onExitCommand { text = ""; model.focusText() }.accessibilityIdentifier("end.title")
      }
      Button("Keep Writing") { if let p = model.project { model.finish(p.id, false); model.focusText() } }.buttonStyle(InGlass()).control("end.reopen", "Mark as unfinished and keep writing")
    }.font(.body).padding(.leading, model.untitled ? 18 : 6).padding(.trailing, 6).frame(height: 40).floating(Capsule()).padding(.horizontal, 12)
  }
}
/// What drawing needs, in plain words, only when it is first wanted.
private struct NeedsCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Your first panel is waiting").font(.headline)
      Text("Drawings and second opinions use your own Claude or Codex, or a model on this Mac. \(model.needs ?? "")").font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 2) {
        Button("Check Again") { model.checkAgain() }.buttonStyle(InGlass()).control("needs.check", "Check again")
        Button("Later") { model.later() }.buttonStyle(InGlass()).control("needs.later", "Later")
      }.font(.body.weight(.medium)).padding(.leading, -10)
    }.padding(.leading, 20).padding(.trailing, 20).padding(.top, 16).padding(.bottom, 10).frame(width: 440, alignment: .leading).floating(RoundedRectangle(cornerRadius: 22, style: .continuous))
  }
}

private struct TurnView: View {
  let turn: PageTurn
  @State private var t = 0.0
  var body: some View {
    // The old page swings up and away on its left edge; the new one lies underneath.
    ZStack {
      Image(nsImage: turn.after).opacity(0.4 + 0.6 * t)
      Image(nsImage: turn.before).rotation3DEffect(.degrees(-96 * t), axis: (0, 1, 0), anchor: .leading, perspective: 0.35).shadow(color: .black.opacity(0.22 * (1 - t)), radius: 18, x: 8).opacity(t > 0.96 ? 0 : 1)
    }.onAppear { withAnimation(.spring(duration: 0.8, bounce: 0)) { t = 1 } }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

// MARK: Lenses

struct LensBar: View {
  @Environment(AppModel.self) private var model
  @State private var text = ""
  @FocusState private var focused: Bool
  var body: some View {
    Group {
      if let what = model.asking {
        HStack(spacing: 10) {
          Image(systemName: what == .note ? "text.bubble" : "questionmark.bubble").foregroundStyle(.secondary)
          TextField(what == .note ? "Note to yourself about this passage" : "Ask anything about this passage", text: $text)
            .textFieldStyle(.plain).focused($focused).onSubmit { let t = text; text = ""; model.answer(t) }
            .onExitCommand { text = ""; model.stopAsking() }.accessibilityIdentifier("lens.ask.field")
          if what == .question, !model.agentsHere.isEmpty {
            @Bindable var m = model
            Picker("To", selection: $m.askTo) { Text("Claude").tag(""); ForEach(model.agentsHere, id: \.self) { Text($0).tag($0) } }.pickerStyle(.menu).buttonStyle(.borderless).labelsHidden().fixedSize().control("lens.ask.to", "Who to ask")
          }
        }.font(.body).padding(.horizontal, 16).frame(width: 440, height: 40).floating(Capsule())
          .onAppear { focused = true; if !model.agentsHere.contains(model.askTo) { model.askTo = "" } }.onDisappear { text = "" }
      } else {
        ViewThatFits(in: .horizontal) { row(symbols: false); row(symbols: true) }.padding(.horizontal, 6).frame(height: 40).floating(Capsule())
      }
    }.padding(.horizontal, 12)
  }
  private func row(symbols: Bool) -> some View {
    HStack(spacing: 0) {
      ForEach(Lens.allCases, id: \.self) { l in
        Button { if l == .ask { model.startAsking(.question) } else { model.look(l) } } label: {
          HStack(spacing: 5) {
            if symbols { Image(systemName: l.symbol) } else { Text(l.short) }
            Text(l.key.uppercased()).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          }.fixedSize()
        }.buttonStyle(InGlass()).control("lens.\(l.rawValue)", l.label, "cmd+\(l.key.uppercased())").help("\(l.label)  ⌘\(l.key.uppercased())")
      }
    }.font(.body)
  }
}
extension Lens {
  var symbol: String { switch self { case .pov: return "person.2"; case .extend: return "arrow.up.left.and.arrow.down.right"; case .factcheck: return "checkmark.seal"; case .question: return "questionmark"; case .reader: return "eyeglasses"; case .ask: return "text.magnifyingglass" } }
}

/// Holds the card just under the passage it is about, wherever that scrolls to, inside the visible page.
private struct CardLayer: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let g = model.editor.geometry
    ZStack(alignment: .topLeading) {
      Color.clear.allowsHitTesting(false)
      if let c = model.card {
        let _ = g.layout
        let s = model.editor.span(c.range), below = s.bottom - g.scrollY + 8, above = s.top - g.scrollY - 8
        let from = UnitPoint(x: 0.5, y: max(0, min(1, below / max(1, g.view.height))))
        CardPlace(below: below, above: above, low: g.view.height - 74, middle: g.textX + g.column / 2) { LensCard(card: c) }
          .transition(.asymmetric(insertion: Motion.enter(.scale(scale: 0.86, anchor: from)), removal: Motion.enter(.scale(scale: 0.92, anchor: from))))
          .id(c.id)
      } else if let w = model.word {
        let _ = g.layout
        let s = model.editor.span(w.range), below = s.bottom - g.scrollY + 6, above = s.top - g.scrollY - 6
        CardPlace(below: below, above: above, low: g.view.height - 74, middle: g.textX + g.column / 2) { WordView(word: w) }.transition(Motion.enter(.scale(scale: 0.9, anchor: UnitPoint(x: 0.5, y: max(0, min(1, below / max(1, g.view.height))))))).id(w.id)
      }
    }
  }
}
/// Just under the passage; over it when there is no room below; and never outside what can be seen.
private struct CardPlace: Layout {
  var below: CGFloat, above: CGFloat, low: CGFloat, middle: CGFloat
  private var top: CGFloat { 64 }
  init(below: CGFloat, above: CGFloat, low: CGFloat, middle: CGFloat) { self.below = below; self.above = above; self.low = low; self.middle = middle }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
  func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let w = min(460, b.width - 40), p = ProposedViewSize(width: w, height: max(120, low - top)), h = subviews[0].sizeThatFits(p).height
    let y = below >= top - 40 && below + h <= low ? max(top, below) : above <= low && above - h >= top ? above - h : max(top, low - h)
    subviews[0].place(at: CGPoint(x: b.minX + min(max(20, middle - w / 2), b.width - w - 20), y: b.minY + y), anchor: .topLeading, proposal: p)
  }
}

struct LensCard: View {
  @Environment(AppModel.self) private var model
  let card: CardState
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline) {
        if let b = card.by { Text(b).font(.subheadline.weight(.semibold)).foregroundStyle(model.color(b).color) } else { Text(card.lens.label).font(.subheadline).foregroundStyle(.secondary) }
        Spacer()
        Button { model.closeCard() } label: { Image.named("xmark", "Close").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }.buttonStyle(InGlass(pad: 8)).control("card.close", "Close", "esc")
      }.padding(.leading, 20).padding(.trailing, 10).padding(.top, 8)
      switch card.phase {
      case .loading: Waiting(text: card.lens.waiting).padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 2)
      case .failed(let m): Text(m).font(.body).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 2)
      case .result(let r):
        let words = CardBody(card: card, result: r).padding(.horizontal, 20).padding(.top, 2).padding(.bottom, 12)
        ViewThatFits(in: .vertical) { words; ScrollView { words } }
        HStack(spacing: 2) {
          if card.by == nil { Button("Keep in Margin") { model.keepCard() }.buttonStyle(InGlass()).control("card.keep", "Keep in the margin") }
          Button("Insert Below") { model.insertCard() }.buttonStyle(InGlass()).control("card.insert", "Insert below the passage")
          Spacer()
        }.font(.body.weight(.medium)).padding(.horizontal, 10).padding(.bottom, 10)
      }
    }
    .floating(RoundedRectangle(cornerRadius: 22, style: .continuous))
    .onHover { model.cardHovered = $0 }
    .onContinuousHover { if case .active = $0 { NSCursor.arrow.set() } }
    .accessibilityElement(children: .contain).accessibilityLabel("\(card.lens.label) card")
  }
}
struct Waiting: View {
  let text: String
  @State private var on = false
  var body: some View {
    HStack(spacing: 10) { ProgressView().controlSize(.small); Text(text).font(.body).foregroundStyle(.secondary) }
  }
}
private struct CardBody: View {
  @Environment(AppModel.self) private var model
  let card: CardState, result: LensResult
  var body: some View {
    let choosing = result.items.count > 1 && (card.lens == .extend || card.lens == .pov || card.lens == .ask)
    VStack(alignment: .leading, spacing: 14) {
      if !result.headline.isEmpty, card.lens != .question, result.headline.lowercased() != card.lens.label.lowercased() { Text(result.headline).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true) }
      ForEach(Array(result.items.enumerated()), id: \.offset) { i, it in
        let row = VStack(alignment: .leading, spacing: 3) {
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let v = it.verdict { Verdict(v: v) }
            if !it.label.isEmpty, it.label != result.headline { Text(it.label).font(.headline).fixedSize(horizontal: false, vertical: true) }
          }
          Text(it.text).font(card.lens == .question ? .title3.weight(.medium) : .body).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
          if let s = it.sources, !s.isEmpty {
            VStack(alignment: .leading, spacing: 2) { ForEach(Array(s.enumerated()), id: \.offset) { _, x in if let u = URL(string: x.url), ["http", "https"].contains(u.scheme) { Link(destination: u) { Label(x.title.isEmpty ? u.host() ?? x.url : x.title, systemImage: "arrow.up.right").labelStyle(Source()) }.help(x.url) } } }.padding(.top, 3)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        if choosing {
          Button { model.card?.pick = i } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) { Image(systemName: card.pick == i ? "largecircle.fill.circle" : "circle").foregroundStyle(card.pick == i ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary)); row }.contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityAddTraits(card.pick == i ? .isSelected : []).accessibilityLabel("\(it.label). \(it.text)")
        } else { row }
      }
      if !result.others.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          Text("See it as").font(.subheadline).foregroundStyle(.secondary)
          Flow(spacing: 6) { ForEach(result.others, id: \.self) { n in Button(n) { model.lookAgain(as: n) }.buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.regular) } }
        }
      }
    }
  }
  private struct Source: LabelStyle { func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 4) { c.title.lineLimit(1); c.icon.imageScale(.small) }.font(.callout) } }
}
private struct Verdict: View {
  let v: String
  var body: some View {
    let (s, c, l): (String, Color, String) = v == "holds" ? ("checkmark.circle.fill", .green, "Holds") : v == "wrong" ? ("xmark.circle.fill", .red, "Wrong") : ("questionmark.circle.fill", .orange, "Unclear")
    HStack(spacing: 4) { Image(systemName: s).foregroundStyle(c); Text(l).font(.headline) }.accessibilityElement(children: .combine)
  }
}
/// Lays words out like text, wrapping to the next line when full.
struct Flow: Layout {
  var spacing: CGFloat = 6
  func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { run(p.width ?? 400, subviews) { _, _ in } }
  func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { _ = run(b.width, subviews) { i, p in subviews[i].place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) } }
  private func run(_ w: CGFloat, _ s: Subviews, _ put: (Int, CGPoint) -> Void) -> CGSize {
    var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0
    for i in s.indices { let z = s[i].sizeThatFits(.unspecified); if x > 0, x + z.width > w { x = 0; y += h + spacing; h = 0 }; put(i, CGPoint(x: x, y: y)); x += z.width + spacing; h = max(h, z.height) }
    return CGSize(width: w, height: y + h)
  }
}

// MARK: Margin

/// Marks in the left margin level with the words they are about.
private struct MarginMarks: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let g = model.editor.geometry, _ = g.layout
    let x = g.rtl ? g.textX + g.column + 24 : g.textX - 30
    ZStack(alignment: .topLeading) {
      Color.clear.allowsHitTesting(false)
      ForEach(rows(g), id: \.id) { r in
        if let p = r.pointer {
          Text("\(p.author): \(p.label)").font(.callout.weight(.medium)).lineLimit(1).padding(.horizontal, 10).padding(.vertical, 5)
            .foregroundStyle(.white).background(model.color(p.author).readable(on: .white, 4.6).color, in: Capsule()).fixedSize()
            .offset(x: g.textX, y: r.y - 26).transition(Motion.enter(.scale(scale: 0.9, anchor: .bottomLeading)))
        } else if let n = r.note { NoteMark(note: n).offset(x: x - 12, y: r.y + model.editor.spec.line / 2 - 12) }
      }
    }
  }
  private struct Row { var id: String; var y: CGFloat; var note: Note?; var pointer: (author: String, label: String)? }
  private func rows(_ g: EditorGeometry) -> [Row] {
    var out: [Row] = [], used: [CGFloat] = []
    for m in model.editor.view.marks.sorted(by: { $0.range.location < $1.range.location }) {
      var y = model.editor.lineTop(m.range.location) - g.scrollY
      if let p = model.pointers.first(where: { $0.id == m.id }) { out.append(Row(id: m.id, y: y, pointer: (p.author, p.label))); continue }
      guard let n = model.notes.first(where: { $0.id == m.id }) else { continue }
      while used.contains(where: { abs($0 - y) < 22 }) { y += 22 }
      used.append(y)
      if y > 40, y < g.view.height + 20 { out.append(Row(id: m.id, y: y, note: n)) }
    }
    return out
  }
}
private struct NoteMark: View {
  @Environment(AppModel.self) private var model
  let note: Note
  var body: some View {
    let open = Binding(get: { model.openNote == note.id }, set: { v in if v { model.openNote = note.id } else if model.openNote == note.id { model.openNote = nil } })
    Button { model.openNote = model.openNote == note.id ? nil : note.id } label: {
      Image(systemName: note.kind == .proposal ? "pencil.circle.fill" : note.author == "you" ? "bookmark.circle.fill" : "text.bubble.fill").font(.system(size: 14)).foregroundStyle(model.color(note.author).color).frame(width: 24, height: 24).contentShape(Rectangle())
    }.buttonStyle(.plain).control("note.\(note.id)", "\(note.author == "you" ? "Your note" : note.kind == .proposal ? "Proposal from \(note.author)" : "Note from \(note.author.capitalizedFirst)"): \(note.text)")
      .popover(isPresented: open, arrowEdge: .leading) { NoteView(note: note) }
  }
}
extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
struct NoteView: View {
  @Environment(AppModel.self) private var model
  let note: Note
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(note.author == "you" ? (note.to.map { "You asked \($0)" } ?? "Your Note") : note.author.capitalizedFirst).font(.headline)
      Text(note.text).font(.body).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
      if note.kind == .proposal, let r = note.replacement {
        VStack(alignment: .leading, spacing: 6) {
          Text(note.quote).strikethrough(color: .secondary).foregroundStyle(.secondary)
          if r.isEmpty { Text("Cut these words").italic() } else { Text(r) }
        }.font(model.palette.paper.voice(17)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
      }
      Thread_(note: note)
      HStack {
        Spacer()
        Button(note.kind == .proposal ? "Dismiss" : "Remove") { model.resolve(note.id, .dismissed) }.control("note.dismiss", "Dismiss this note")
        if note.kind == .proposal { Button("Accept") { model.accept(note.id) }.buttonStyle(.borderedProminent).control("note.accept", "Accept this edit") }
      }
    }.padding(16).frame(width: 320)
  }
}

// MARK: Toolbar

struct WritingToolbar: ToolbarContent {
  @Environment(AppModel.self) private var model
  var body: some ToolbarContent {
    ToolbarItem(placement: .navigation) { Button { model.goBack() } label: { Label("All Writing", systemImage: "chevron.backward") }.control("drawer.open", "All Writing", "cmd+L").help("All Writing  ⌘L") }
    if #available(macOS 26.0, *) { ToolbarItem(placement: .navigation) { TitleField() }.sharedBackgroundVisibility(.hidden) } else { ToolbarItem(placement: .navigation) { TitleField() } }
    if #available(macOS 26.0, *) { ToolbarSpacer(.flexible) } else { ToolbarItem { Spacer() } }
    ToolbarItemGroup(placement: .primaryAction) {
      if model.stripShown {
        Menu {
          Button("Draw This Beat") { model.drawBeat(model.caretBeat) }
          Button(model.undrawn.isEmpty ? "Everything So Far Is Drawn" : "Draw Everything So Far (\(model.undrawn.count))") { model.confirmDrawEverything() }.disabled(model.undrawn.isEmpty)
          if model.queue != nil { Button("Stop Drawing") { model.stopDrawing() } }
        } label: { if let q = model.queue { Text("\(q.done + 1) of \(q.of)").monospacedDigit() } else { Label { Text("Draw") } icon: { Image.named("pencil.and.scribble", "Draw This Beat") } } } primaryAction: { model.drawBeat(model.caretBeat) }
          .control("strip.draw", "Draw this beat", "shift+cmd+D").help("Draw This Beat  ⇧⌘D")
        Menu {
          Picker("Style", selection: Binding(get: { model.project?.style ?? .midnightInk }, set: { s in model.change(model.project?.id) { $0.style = s } })) { ForEach(PanelStyle.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.inline)
          Divider()
          Button("Try This Beat in Other Styles…") { model.tryStyles(nil) }
        } label: { Label("Style", systemImage: "paintpalette") }.control("strip.style", "Drawing style").help("Drawing Style")
        Menu { ReelChoices(id: model.project?.id ?? "", chapters: model.chapters.map { ($0.id, $0.title) }) } label: { Label { Text("Reel") } icon: { Image.named("play.rectangle", "Play This Chapter as a Reel") } } primaryAction: { model.playReel(model.project?.id ?? "", chapter: model.caretBeat?.chapter ?? 0) }
          .control("strip.reel", "Play this chapter as a reel").help("Play This Chapter as a Reel")
      }
    }
    if #available(macOS 26.0, *) { ToolbarSpacer(.fixed) }
    ToolbarItemGroup(placement: .primaryAction) {
      Button { model.toggleVoice() } label: { Label("Voice Note", systemImage: model.speaking == nil ? "mic" : "mic.fill") }.control("voice.record", model.speaking == nil ? "Record a voice note" : "Finish the voice note", "shift+cmd+R").help(model.speaking == nil ? "Record a Voice Note  ⇧⌘R" : "Finish  ⇧⌘R")
      Button { if let p = model.project { model.flush(); model.showing = .history(p) } } label: { Label("History", systemImage: "clock.arrow.circlepath") }.control("history.open", "History", "opt+cmd+H").help("History  ⌥⌘H")
      Button { model.toggleInspector() } label: { Label("Strip, Story and Voice", systemImage: "sidebar.trailing") }.control("strip.toggle", "Show or hide what is beside the page").help("Show or Hide Strip, Story and Voice")
    }
  }
}
struct ReelChoices: View {
  @Environment(AppModel.self) private var model
  let id: String, chapters: [(Int, String)]
  var body: some View { ForEach(chapters, id: \.0) { c in Button(c.1.isEmpty ? (chapters.count > 1 ? "Opening" : "Play Reel") : c.1) { model.playReel(id, chapter: c.0) } } }
}
private struct TitleField: View {
  @Environment(AppModel.self) private var model
  @State private var text = ""
  /// The piece whose title is being typed. It is this one that gets it, even if another has been opened meanwhile.
  @State private var of: String?
  @FocusState private var on: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      TextField("Title", text: $text).textFieldStyle(.plain).font(.headline).focused($on).fixedSize().frame(maxWidth: 220, alignment: .leading).clipped().opacity(on ? 1 : 0.01)
        .overlay(alignment: .leading) { if !on { Text(text).font(.headline).lineLimit(1).truncationMode(.tail).allowsHitTesting(false) } }
        .onSubmit { keep(); on = false; model.focusText() }.onExitCommand { of = nil; text = model.project?.title ?? ""; on = false; model.focusText() }
        .onChange(of: text) { _, t in if of == nil, let p = model.project, t != p.title { of = p.id } }
        .onChange(of: on) { _, v in if !v { keep(); text = model.project?.title ?? "" } }.onDisappear { keep() }
        .control("editor.title", "Title")
      HStack(spacing: 5) {
        if let p = model.presence { Circle().fill(model.color(p.name).readable(on: model.palette.c.room, 3).color).frame(width: 7, height: 7); Text("\(p.name) \(p.doing)") } else { Text(Say.words(model.words)) }
      }.font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).accessibilityElement(children: .combine)
    }.padding(.horizontal, 6)
      .onChange(of: [model.project?.id, model.project?.title], initial: true) { was, now in
        if was[0] != now[0] { keep(); on = false }
        if of == nil { text = now[1] ?? "" }
      }
  }
  private func keep() { if let of, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { model.rename(text, of) }; of = nil }
}
extension AppModel {
  func confirmDrawEverything() {
    let n = undrawn.count
    guard n > 12, let w = window else { drawEverything(); return }
    let a = NSAlert(); a.messageText = "Draw \(n) panels?"; a.informativeText = "They are drawn one after another with your own AI account. You can keep writing, and stop at any time."
    a.addButton(withTitle: "Draw"); a.addButton(withTitle: "Cancel")
    a.beginSheetModal(for: w) { r in if r == .alertFirstButtonReturn { self.drawEverything() } }
  }
}
