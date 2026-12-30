import ATCore
import SwiftUI

/// Home. Unfinished work, led by the last thing written in each piece, with the caret still waiting after it.
struct DrawerView: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  @State private var caretOn = true
  @FocusState private var here: Bool
  @State private var renaming: Piece?
  @State private var newTitle = ""
  @State private var trashing: Piece?
  private let beat = Timer.publish(every: 0.55, on: .main, in: .common).autoconnect()
  var body: some View {
    let open = model.pieces.filter { !$0.project.finished }, done = model.pieces.filter(\.project.finished)
    Group {
      if model.pieces.isEmpty { if model.loadedPieces { FirstLine(caretOn: caretOn) } else { Color.clear } } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 22) {
            ForEach(Array(open.enumerated()), id: \.element.place) { i, p in row(p, first: i == 0) }
            if !done.isEmpty {
              Text("Finished").font(.headline).foregroundStyle(palette.c.roomFaint.color).padding(.top, 20)
              ForEach(done, id: \.place) { p in row(p, first: false) }
            }
            if model.trashedCount > 0 { Button("Trash") { model.showing = .trash }.buttonStyle(.plain).font(.headline).foregroundStyle(palette.c.roomFaint.color).padding(.top, 20).control("drawer.trash", "Trash, \(model.trashedCount == 1 ? "1 piece" : "\(model.trashedCount) pieces")") }
          }.padding(.horizontal, 40).padding(.top, 76).padding(.bottom, 48).frame(maxWidth: 940).frame(maxWidth: .infinity)
        }.overlay(alignment: .top) { LinearGradient(stops: [.init(color: palette.c.room.color, location: 0.55), .init(color: palette.c.room.color.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 68).allowsHitTesting(false) }
      }
    }
    .focusable(!model.pieces.isEmpty).focusEffectDisabled().focused($here).onAppear { here = true }.onChange(of: model.pieces.isEmpty) { here = true }
    .onKeyPress(.return) { if let p = open.first { model.open(p.id, caret: p.caret); return .handled }; return .ignored }
    .onReceive(beat) { _ in if !Motion.still { caretOn.toggle() } else if !caretOn { caretOn = true } }
    .toolbar {
      if #available(macOS 26.0, *) { ToolbarSpacer(.flexible) } else { ToolbarItem { Spacer() } }
      ToolbarItem(placement: .primaryAction) {
        Menu { ForEach(WorkKind.allCases, id: \.self) { k in Button(k.label) { model.begin(k) } }; Divider(); Button("Open a File…") { NSApp.sendAction(#selector(AppDelegate.openFile(_:)), to: nil, from: nil) } } label: { Label { Text("New") } icon: { Image.named("square.and.pencil", "New Story") } } primaryAction: { model.begin(.story) }
          .control("drawer.new", "New", "cmd+N").help("New Story  ⌘N")
      }
    }
    .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { p in TextField("Title", text: $newTitle); Button("Rename") { model.rename(newTitle, p.id) }; Button("Cancel", role: .cancel) {} }
    .confirmationDialog("Move “\(trashing?.project.title ?? "")” to the trash?", isPresented: Binding(get: { trashing != nil }, set: { if !$0 { trashing = nil } }), presenting: trashing) { p in Button("Move to Trash", role: .destructive) { model.trash(p.id) }; Button("Cancel", role: .cancel) {} } message: { _ in Text("You can put it back at any time.") }
  }
  private func row(_ p: Piece, first: Bool) -> some View {
    PieceRow(piece: p, first: first, caretOn: caretOn, rename: { newTitle = p.project.title; renaming = p }, trash: { trashing = p })
      .transition(.opacity)
  }
}

private struct PieceRow: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  let piece: Piece, first: Bool, caretOn: Bool, rename: () -> Void, trash: () -> Void
  @State private var over = false
  @State private var frame = CGRect.zero
  var body: some View {
    let p = piece.project, paper = model.paper(of: p), own = paper.colors(mood: piece.panels.last?.mood, dark: palette.dark), size: CGFloat = p.finished ? 20 : first ? 34 : 27
    Button {
      if let w = model.window { model.growFrom = UnitPoint(x: frame.midX / max(1, w.frame.width), y: frame.midY / max(1, w.frame.height)) }
      model.open(p.id, caret: piece.caret)
    } label: {
      HStack(alignment: .center, spacing: 28) {
        VStack(alignment: .leading, spacing: first ? 14 : 10) {
          (Text(piece.lastLine.isEmpty ? "" : piece.lastLine + "\u{2009}") + Text(Image(nsImage: PieceRow.caret(size, block: paper == .bluescreen))).foregroundColor((paper == .bluescreen || paper == .onebit ? own.ink : own.accent).color.opacity(caretOn && !p.finished ? 1 : 0)).baselineOffset(-size * 0.14))
            .font(paper.voice(size)).foregroundStyle(own.ink.color).large(size, paper).lineLimit(4).reading(piece.lastLine)
          if let n = piece.next { Text("And then: \(n)").font(paper.voice(16).italic()).foregroundStyle(own.faint.color).lineLimit(2).reading(n) }
          HStack(spacing: 0) {
            Text(p.title).fontWeight(.semibold).foregroundStyle(own.ink.color).lineLimit(1).layoutPriority(0)
            Text("   \(Say.words(piece.words)), \(p.finished ? "finished" : Say.left(p.modified))").foregroundStyle(own.faint.color).lineLimit(1).layoutPriority(1)
          }.font(.callout)
        }
        if !piece.panels.isEmpty { Overlap(piece: piece, height: first ? 148 : p.finished ? 84 : 112) }
      }
      .padding(.leading, paper == .exercisebook ? 44 : 32).padding(.trailing, 28).padding(.vertical, first ? 30 : p.finished ? 16 : 22)
      .background { Slip(paper: paper, colors: own) }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .control("drawer.row.\(p.id)", "\(p.title), \(Say.words(piece.words)), \(p.finished ? "finished" : Say.left(p.modified)). Last line: \(piece.lastLine)")
    .overlay(alignment: .topTrailing) {
      Menu { actions } label: { Image(systemName: "ellipsis").frame(width: 26, height: 26) }.menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).fixedSize().tint(own.faint.color).padding(8).opacity(over ? 1 : 0).accessibilityLabel("More for \(p.title)")
    }
    .contextMenu { actions }
    .scaleEffect(over && !Motion.still ? 1.006 : 1)
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
    .onHover { v in withAnimation(Motion.quick) { over = v }; if v { palette.light(piece.panels.last?.mood, over: 0.9) } }
  }
  @ViewBuilder private var actions: some View {
    let p = piece.project
    Button("Continue Writing") { model.open(p.id, caret: piece.caret) }
    if piece.reels.count > 1 { Menu("Play as Reel") { ReelChoices(id: p.id, chapters: piece.reels.map { ($0.index, $0.title) }) } } else { Button("Play as Reel") { model.playReel(p.id, chapter: piece.reels.first?.index ?? 0) }.disabled(piece.reels.isEmpty) }
    Divider()
    Button(p.finished ? "Mark as Unfinished" : "Mark as Finished") { model.finish(p.id, !p.finished) }
    Button("Rename…", action: rename)
    Button("Show History…") { model.showing = .history(p) }
    Divider()
    Button("Move to Trash…", role: .destructive, action: trash)
  }
  private static func caret(_ size: CGFloat, block: Bool) -> NSImage {
    let i = NSImage(size: NSSize(width: block ? size * 0.5 : max(2, size * 0.075), height: size * 0.92), flipped: false) { r in NSColor.black.setFill(); r.fill(); return true }
    i.isTemplate = true; return i
  }
}

/// The latest panels, a short overlap at the right edge.
private struct Overlap: View {
  let piece: Piece, height: CGFloat
  @Environment(AppModel.self) private var model
  var body: some View {
    let w = (height * 0.75).rounded(), n = piece.panels.count
    HStack(spacing: -w * 0.62) {
      ForEach(Array(piece.panels.enumerated()), id: \.element.id) { i, p in
        PanelView(panel: p, folder: model.store.panelFolder(of: piece.id), width: w, height: height).allowsHitTesting(false).zIndex(Double(i)).scaleEffect(1 - 0.06 * CGFloat(n - 1 - i), anchor: .bottomLeading)
      }
    }.fixedSize().accessibilityHidden(true)
  }
}

/// How a piece looks lying in the drawer, on each page.
struct Slip: View {
  let paper: Paper, colors: PageColors
  @Environment(\.displayScale) private var scale
  var body: some View {
    switch paper {
    case .office, .typewriter:
      RoundedRectangle(cornerRadius: 3, style: .continuous).fill(colors.page.color).shadow(color: .black.opacity(0.14), radius: 1.5, y: 1).shadow(color: .black.opacity(0.08), radius: 12, y: 5)
    case .bluescreen: RoundedRectangle(cornerRadius: 14, style: .continuous).fill(colors.page.color).shadow(color: .black.opacity(0.16), radius: 12, y: 5)
    case .onebit:
      GeometryReader { g in Canvas { x, s in x.withCGContext { Surface.draw(.onebit, spec: Paper.onebit.text(kind: .story, scale: 1, face: ""), colors: colors, frame: SheetFrame(sheet: CGRect(x: 0, y: 0, width: g.size.width.rounded(), height: g.size.height.rounded()), textX: 0, textY: 0, column: 1), dirty: CGRect(origin: .zero, size: s), scale: scale, in: $0) } }.frame(width: g.size.width + 10, height: g.size.height + 10) }
    case .exercisebook:
      // A cover: coloured card, a darker cloth spine, and the written label the words sit on.
      ZStack(alignment: .leading) {
        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(colors.body.color)
        UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7, style: .continuous).fill(colors.body.mix(.black, 0.28).color).frame(width: 14)
        RoundedRectangle(cornerRadius: 3).fill(colors.page.color).padding(.leading, 26).padding(.trailing, 12).padding(.vertical, 12)
        RoundedRectangle(cornerRadius: 2).strokeBorder(colors.margin.color.opacity(0.7), lineWidth: 0.75).padding(.leading, 30).padding(.trailing, 16).padding(.vertical, 16)
      }.shadow(color: .black.opacity(0.18), radius: 2, y: 1).shadow(color: .black.opacity(0.1), radius: 12, y: 5)
    }
  }
}

/// An empty library is one caret and four ways to start.
private struct FirstLine: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  let caretOn: Bool
  @FocusState private var here: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 28) {
      Button { model.begin(.story) } label: { HStack(alignment: .center, spacing: 6) {
        Text("Start with one line").font(palette.paper.voice(40))
        Rectangle().fill(palette.c.roomAccent.color).frame(width: 3, height: 40).opacity(caretOn ? 1 : 0)
      }.foregroundStyle(palette.c.roomInk.color).contentShape(Rectangle()) }.buttonStyle(.plain).control("drawer.first", "Start with one line")
      HStack(spacing: 10) { ForEach(WorkKind.allCases, id: \.self) { k in Button { model.begin(k) } label: { Text(k.label).padding(.horizontal, 6) }.quietButton().controlSize(.large).control("drawer.new.\(k.rawValue)", "New \(k.label)") } }
      Text("Or drop an old draft here.").font(.body).foregroundStyle(palette.c.roomFaint.color)
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .focusable().focusEffectDisabled().focused($here).onAppear { here = true }
      // It looks like a place to type, so it is one.
      .onKeyPress(phases: .down) { k in
        if !model.firstKeys.isEmpty, let e = NSApp.currentEvent, e.type == .keyDown { model.beginTyping(e); return .handled }      // spaces too, once it has begun
        guard k.modifiers.isDisjoint(with: [.command, .control]), let c = k.characters.unicodeScalars.first, c.value > 32, c.value != 127, !(0xF700...0xF8FF).contains(c.value), let e = NSApp.currentEvent, e.type == .keyDown else { return .ignored }
        model.beginTyping(e); return .handled
      }
  }
}
