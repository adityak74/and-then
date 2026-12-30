import ATCore
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.colorScheme) private var scheme
  @State private var dropping = false
  @State private var pointer = CGPoint.zero
  var body: some View {
    @Bindable var model = model
    ZStack {
      model.palette.c.room.color
      switch model.screen {
      case .firstRun: PageChooser(first: true, start: model.prefs.paper).transition(.opacity)
      case .drawer: DrawerView().transition(.opacity)
      case .writing: WritingView().transition(Motion.still ? .opacity : .scale(scale: 0.9, anchor: model.growFrom).combined(with: .opacity))
      }
      VStack(spacing: 8) { ForEach(model.notices) { NoticeView(notice: $0) } }.padding(.top, 62).frame(maxHeight: .infinity, alignment: .top)
      if model.agentView { AgentLabels() }
      if dropping { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.tint, lineWidth: 3).padding(6).allowsHitTesting(false) }
    }
    .ignoresSafeArea()
    .bareToolbar()
    .frame(minWidth: 720, minHeight: 480)
    .environment(model.palette)
    .onChange(of: scheme, initial: true) { _, s in model.palette.set(dark: s == .dark) }
    .onContinuousHover { if case .active(let p) = $0 { if abs(p.x - pointer.x) + abs(p.y - pointer.y) > 3 { if pointer != .zero { model.stir() }; pointer = p } } }
    .dropDestination(for: URL.self) { u, _ in model.importFiles(u); return true } isTargeted: { dropping = $0 }
    .sheet(item: $model.showing, onDismiss: { if model.tries.isEmpty == false { model.endTries() }; if model.reel != nil { model.endReel() }; model.focusText() }) { s in
      Group { switch s { case .history(let p): HistoryView(project: p); case .styles(let b): StylesView(beat: b); case .reel: ReelView(); case .pages: PageChooser(first: false, start: model.prefs.paper).frame(width: 760, height: 620); case .trash: TrashView() } }
        .environment(model).environment(model.palette)
    }
  }
}

private struct NoticeView: View {
  @Environment(AppModel.self) private var model
  let notice: Notice
  var body: some View {
    // One line when it fits, otherwise lines that fill the width.
    ViewThatFits(in: .horizontal) { row.fixedSize(); row }.frame(maxWidth: 560)
      .transition(Motion.enter(.move(edge: .top)))
  }
  private var row: some View {
    HStack(spacing: 12) {
      Text(notice.text).font(.body).fixedSize(horizontal: false, vertical: true)
      if let a = notice.action { Button(a) { close(); notice.run?() }.buttonStyle(.link).fixedSize() }
      Button("Close") { close() }.buttonStyle(InGlass()).fixedSize()
    }.padding(.leading, 18).padding(.trailing, 6).padding(.vertical, 5).floating(RoundedRectangle(cornerRadius: 20, style: .continuous))
  }
  private func close() { withAnimation(Motion.quick) { model.notices.removeAll { $0.id == notice.id } } }
}
