import AVKit
import ATCore
import ATStore
import SwiftUI
import UniformTypeIdentifiers

/// "Where did you first write?" One question, large live pages, one button.
struct PageChooser: View {
  @Environment(AppModel.self) private var model
  @Environment(\.colorScheme) private var scheme
  let first: Bool
  @State private var at: Paper?
  init(first: Bool, start: Paper) { self.first = first; _at = State(initialValue: start) }
  var body: some View {
    GeometryReader { g in
      // Everything but the card keeps its height; in a low window the card and the gaps around it give way.
      let low = g.size.height < 620, gap: CGFloat = low ? 14 : 36, rest: CGFloat = (first ? 256 : 222) + gap * 2
      let w = max(200, min(first ? 640 : 520, g.size.width - 160, (g.size.height - rest) * 760 / 480)), k = w / PagePreview.size.width
      VStack(spacing: 0) {
        Spacer(minLength: low ? 8 : 20)
        Text(first ? "Where did you first write?" : "Choose a Page").font(.largeTitle.weight(.semibold))
        ScrollViewReader { pages in ScrollView(.horizontal) {
          // Each page has the whole width as its place and the places overlap, so wherever scrolling stops a page is in the middle.
          HStack(spacing: w + 28 - g.size.width) {
            ForEach(Paper.offered) { p in
              PagePreview(paper: p, live: at == p).scaleEffect(k).frame(width: w, height: 480 * k)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
                .shadow(color: .black.opacity(at == p ? 0.18 : 0.06), radius: 18, y: 8).opacity(at == p ? 1 : 0.5)
                .onTapGesture { withAnimation(Motion.still ? nil : Motion.room) { at = p } }.accessibilityAddTraits(at == p ? [.isButton, .isSelected] : .isButton).frame(width: g.size.width).id(p)
            }
          }.scrollTargetLayout().padding(.vertical, gap)
        }.scrollIndicators(.never).scrollClipDisabled().scrollTargetBehavior(.viewAligned).scrollPosition(id: $at).frame(height: 480 * k + gap * 2).id(g.size.width)
          // The page named below is the one in the middle, also on opening and after a resize.
          .onAppear { let p = at ?? .office; DispatchQueue.main.async { pages.scrollTo(p, anchor: .center); at = p } }
          .onChange(of: g.size.width) { let p = at ?? .office; DispatchQueue.main.async { pages.scrollTo(p, anchor: .center); at = p } } }
        Text((at ?? .office).label).font(.title2.weight(.semibold)).contentTransition(.opacity)
        Text((at ?? .office).memory).font(.title3).foregroundStyle(.secondary).padding(.top, 2)
        if Paper.offered.count > 1 { HStack(spacing: 8) { ForEach(Paper.offered) { p in Circle().fill(.primary.opacity(at == p ? 0.75 : 0.2)).frame(width: 7, height: 7) } }.padding(.top, low ? 10 : 18).accessibilityHidden(true) }
        Button { done() } label: { Text(first ? "Start Writing" : "Use This Page").frame(minWidth: 120) }.mainButton().controlSize(.extraLarge).keyboardShortcut(.defaultAction).padding(.top, low ? 14 : 22).control("page.use", first ? "Start writing" : "Use this page")
        if first { Button("Bring Something Unfinished") { bring() }.buttonStyle(.link).font(.body).padding(.top, low ? 8 : 14).control("page.bring", "Bring something unfinished") }
        Spacer(minLength: low ? 12 : 24)
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(first ? Color(nsColor: .windowBackgroundColor) : .clear)
    .background { Button("") { if first { model.skipBeginning() } else { model.showing = nil } }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    .focusable().focusEffectDisabled().onMoveCommand { d in step(d == .left ? -1 : d == .right ? 1 : 0) }
  }
  private func step(_ n: Int) { let a = Paper.offered, i = (a.firstIndex(of: at ?? .office) ?? 0) + n; if a.indices.contains(i) { withAnimation(Motion.still ? nil : Motion.room) { at = a[i] } } }
  private func bring() {
    let o = NSOpenPanel(); o.message = "Choose something you never finished. The original file is not changed."; o.prompt = "Bring It In"
    o.allowedContentTypes = [.plainText, UTType(filenameExtension: "md"), UTType(filenameExtension: "fountain")].compactMap { $0 }
    guard let w = model.window else { return }
    o.beginSheetModal(for: w) { r in if r == .OK { model.bringUnfinished(on: at ?? .office, o.urls) } }
  }
  private func done() {
    let p = at ?? .office
    if first { model.beginWriting(on: p) } else { model.showing = nil; model.choose(p) }
  }
}

/// Everything moved to the trash, each with a way back.
struct TrashView: View {
  @Environment(AppModel.self) private var model
  @State private var all: [TrashedPiece] = []
  var body: some View {
    VStack(spacing: 0) {
      List(all) { t in
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 2) {
            Text(t.project.title).font(.headline).lineLimit(1)
            Text("\(Say.words(t.words)), moved here \(t.date.formatted(date: .abbreviated, time: .shortened))").font(.subheadline).foregroundStyle(.secondary)
          }.accessibilityElement(children: .combine)
          Spacer()
          Button("Put Back") { model.putBack(t.entry); load() }.accessibilityLabel("Put back \(t.project.title)").accessibilityIdentifier("trash.back.\(t.entry)")
        }.padding(.vertical, 5)
      }.overlay { if all.isEmpty { ContentUnavailableView("The Trash Is Empty", systemImage: "trash") } }
      Divider()
      HStack { Text("And Then never empties the trash.").font(.callout).foregroundStyle(.secondary); Spacer(); Button("Done") { model.showing = nil }.keyboardShortcut(.defaultAction).accessibilityIdentifier("trash.done") }.padding(16)
    }.frame(width: 520, height: 400).onAppear(perform: load)
      .background { Button("") { model.showing = nil }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
  }
  private func load() { all = model.store.trashed() }
}

struct HistoryView: View {
  @Environment(AppModel.self) private var model
  let project: Project
  @State private var all: [Snapshot] = []
  @State private var pick: String?
  @State private var text = ""
  @State private var loaded = false
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        List(selection: $pick) {
          ForEach(all) { s in
            VStack(alignment: .leading, spacing: 2) { Text(s.date.formatted(date: .abbreviated, time: .shortened)); Text("\(Say.words(s.words))\(s.reason.isEmpty ? "" : ", \(s.reason.prefix(1).lowercased() + s.reason.dropFirst())")").font(.subheadline).foregroundStyle(.secondary) }.padding(.vertical, 3).tag(s.id)
          }
        }.listStyle(.sidebar).frame(width: 240)
        Divider()
        ScrollView { Text(text).font(model.prefs.paper.voice(17)).lineSpacing(6).frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity).padding(32).textSelection(.enabled) }.background(Color(nsColor: .textBackgroundColor))
          .overlay { if loaded, all.isEmpty { ContentUnavailableView("No Earlier Versions", systemImage: "clock.arrow.circlepath", description: Text("And Then keeps versions as you write.")) } }
      }
      Divider()
      HStack { Text("Going back keeps the current version here too.").font(.callout).foregroundStyle(.secondary); Spacer()
        Button("Cancel", role: .cancel) { model.showing = nil }.keyboardShortcut(.cancelAction)
        Button("Restore") { if let s = all.first(where: { $0.id == pick }) { model.restore(s, of: project) } }.keyboardShortcut(.defaultAction).disabled(pick == nil).control("history.restore", "Restore this version")
      }.padding(16)
    }.frame(width: 860, height: 560)
      .onAppear { all = (try? model.store.snapshots(of: project.id)) ?? []; loaded = true; pick = all.first?.id }
      .onChange(of: pick, initial: true) { _, id in text = all.first { $0.id == id }.flatMap { try? model.store.snapshotText($0, of: project.id) } ?? "" }
  }
}

struct StylesView: View {
  @Environment(AppModel.self) private var model
  let beat: Beat
  var body: some View {
    VStack(spacing: 20) {
      Text("Pick a Style").font(.title2.weight(.semibold))
      HStack(alignment: .top, spacing: 24) {
        ForEach(model.tries) { t in
          VStack(spacing: 12) {
            ZStack {
              if let p = t.panel { Button { model.pick(t, for: beat) } label: { PanelView(panel: p, folder: model.store.panelFolder(of: model.project?.id ?? ""), width: 228, height: 304) }.buttonStyle(.plain).accessibilityLabel("Use \(t.style.label)") }
              else if let e = t.error { Text(e).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(16) } else { DrawingView(seed: t.style.rawValue.hashValue) }
            }.frame(width: 228, height: 304)
            Text(t.style.label).font(.headline)
            Button("Use This") { model.pick(t, for: beat) }.disabled(t.panel == nil)
          }
        }
      }
      HStack { Text("New panels in this piece will follow it.").font(.callout).foregroundStyle(.secondary); Spacer(); Button("Cancel", role: .cancel) { model.endTries() }.keyboardShortcut(.cancelAction) }
    }.padding(28).fixedSize()
  }
}

struct ReelView: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let r = model.reel
    VStack(spacing: 0) {
      ZStack {
        Color.black
        if let u = r?.url { Player(url: u) } else if let e = r?.error { Text(e).foregroundStyle(.white).multilineTextAlignment(.center).padding(40) } else {
          VStack(spacing: 14) { ProgressView(value: r?.progress ?? 0).frame(width: 220).tint(.white); Text("Making the Reel").foregroundStyle(.white.opacity(0.8)) }.environment(\.colorScheme, .dark)
        }
      }.frame(width: 420, height: 600)
      HStack(spacing: 10) {
        VStack(alignment: .leading) { Text(r?.title ?? "").font(.headline).lineLimit(1); if let c = r?.chapter, !c.isEmpty { Text(c).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) } }
        Spacer()
        if let u = r?.url {
          Button { save(u) } label: { Image(systemName: "square.and.arrow.down") }.help("Save As…").accessibilityLabel("Save As")
          ShareLink(item: u) { Image(systemName: "square.and.arrow.up") }.help("Share").accessibilityLabel("Share")
          Button { NSWorkspace.shared.activateFileViewerSelecting([u]) } label: { Image(systemName: "folder") }.help("Reveal in Finder").accessibilityLabel("Reveal in Finder")
        }
        Button("Done") { model.endReel() }.keyboardShortcut(.cancelAction)
      }.padding(16)
    }.frame(width: 420)
  }
  private func save(_ u: URL) {
    let p = NSSavePanel(); p.nameFieldStringValue = u.lastPathComponent; p.allowedContentTypes = [.mpeg4Movie]
    guard let w = model.window?.attachedSheet ?? model.window else { return }
    p.beginSheetModal(for: w) { r in guard r == .OK, let to = p.url, to.standardizedFileURL != u.standardizedFileURL else { return }; do { try Data(contentsOf: u, options: .mappedIfSafe).write(to: to, options: .atomic) } catch { model.say(model.plain(error)) } }
  }
  private struct Player: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> AVPlayerView { let v = AVPlayerView(); v.player = AVPlayer(url: url); v.controlsStyle = .floating; v.player?.play(); return v }
    func updateNSView(_ v: AVPlayerView, context: Context) {}
    static func dismantleNSView(_ v: AVPlayerView, coordinator: ()) { v.player?.pause(); v.player = nil }
  }
}
