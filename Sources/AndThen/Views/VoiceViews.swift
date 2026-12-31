import ATCore
import SwiftUI

/// Sticky paper. The first tag decides its colour, so notes of a kind can be told apart at a glance. Colours are given out in the order tags came up.
@MainActor enum Sticky {
  private static let papers: [UInt32] = [0xFFE680, 0xFFC9D6, 0xBFEBD0, 0xBFE0FA, 0xFFD3A6, 0xDCCFF7]
  static func paper(_ tag: String?, _ m: AppModel) -> RGB {
    let p = m.palette
    if p.paper == .onebit { return p.c.page }
    let c = RGB(hex: papers[(tag.flatMap(m.voiceTagOrder.firstIndex(of:)) ?? 0) % papers.count])
    return p.dark ? c.mix(.black, 0.16) : c
  }
  static func ink(_ p: Palette) -> RGB { p.paper == .onebit ? p.c.ink : RGB(hex: 0x2B2616) }
  static func tilt(_ id: String, _ p: Palette) -> Double { p.paper == .onebit ? 0 : Double(id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % 25) / 10 - 1.2 }
  static func time(_ s: Double) -> String { let n = Int(s.rounded()); return "\(n / 60):\(n % 60 < 10 ? "0" : "")\(n % 60)" }
}

/// Voice notes stuck beside the lines they were said at, in the free margin. Where that is too narrow, each is a small square that opens.
struct StickyLayer: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let g = model.editor.geometry, _ = g.layout
    let free = (g.rtl ? g.textX : g.view.width - g.textX - g.column) - 26, wide = free >= 112, w = wide ? min(176, free) : 30
    StickyColumn {
      ForEach(model.openVoices) { v in
        StickyNote(note: v, wide: wide).frame(width: w).layoutValue(key: Beside.self, value: model.editor.lineTop(model.voiceAt[v.id] ?? v.at) - g.scrollY - 4)
          .transition(Motion.enter(.scale(scale: 1.25).combined(with: .offset(y: -14))))
      }
    }
    .frame(width: w).padding(.horizontal, wide ? 12 : max(6, min(12, (free + 26 - w) / 2)))
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: g.rtl ? .topLeading : .topTrailing)
    .opacity(model.typing ? 0.45 : 1).accessibilityElement(children: .contain).accessibilityLabel("Voice notes")
  }
}
private struct Beside: LayoutValueKey { static let defaultValue: CGFloat = 0 }
/// Each at its own line, or just under the one before when they would cover each other.
private struct StickyColumn: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
  func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var free = -CGFloat.infinity
    for s in subviews.enumerated().sorted(by: { ($0.element[Beside.self], $0.offset) < ($1.element[Beside.self], $1.offset) }).map(\.element) {
      let p = ProposedViewSize(width: b.width, height: nil), y = max(s[Beside.self], free)
      s.place(at: CGPoint(x: b.minX, y: b.minY + y), anchor: .topLeading, proposal: p)
      free = y + s.sizeThatFits(p).height + 8
    }
  }
}

private struct StickyNote: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  let note: VoiceNote, wide: Bool
  var body: some View {
    let paper = Sticky.paper(note.tags?.first, model), ink = Sticky.ink(palette).color
    let open = Binding(get: { model.openVoice == note.id }, set: { v in if v { model.openVoice = note.id } else if model.openVoice == note.id { model.openVoice = nil } })
    Group {
      if wide {
        VStack(alignment: .leading, spacing: 5) {
          HStack(spacing: 7) { PlayButton(note: note, size: 22); Track(note: note); Text(Sticky.time(note.seconds)).font(.caption.monospacedDigit()).opacity(0.7) }
          Button { model.openVoice = note.id } label: {
            VStack(alignment: .leading, spacing: 5) {
              VoiceWords(note: note).font(Font(Fonts.make("Noteworthy-Light", 14))).lineLimit(4).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
              if let t = note.tags, !t.isEmpty { Text(t.joined(separator: " · ")).font(.caption.weight(.semibold)).lineLimit(1).opacity(0.75) }
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).control("voice.\(note.id)", "Voice note: \(note.text ?? "being written down")")
        }.padding(.horizontal, 9).padding(.top, 8).padding(.bottom, 9)
      } else {
        Button { model.openVoice = note.id } label: { Image(systemName: model.playing == note.id ? "speaker.wave.2.fill" : "waveform").font(.system(size: 12, weight: .semibold)).frame(width: 28, height: 28).contentShape(Rectangle()) }
          .buttonStyle(.plain).control("voice.\(note.id)", "Voice note: \(note.text ?? "being written down")")
      }
    }
    .foregroundStyle(ink)
    .background { RoundedRectangle(cornerRadius: palette.paper == .onebit ? 0 : 3, style: .continuous).fill(paper.color).shadow(color: .black.opacity(palette.paper == .onebit ? 0 : 0.2), radius: 5, y: 3) }
    .overlay { if palette.paper == .onebit || Palette.strong { Rectangle().stroke(ink, lineWidth: 1) } }
    .rotationEffect(.degrees(Sticky.tilt(note.id, palette)))
    .contextMenu { VoiceMenu(note: note) }
    .popover(isPresented: open, arrowEdge: .leading) { VoiceView(id: note.id) }
  }
}
private struct VoiceMenu: View {
  @Environment(AppModel.self) private var model
  let note: VoiceNote
  var body: some View {
    Button(model.playing == note.id ? "Stop" : "Play") { model.play(note.id) }
    Button("Insert Below") { model.insertVoice(note.id) }.disabled(note.text?.isEmpty != false)
    Divider()
    Button("Remove", role: .destructive) { model.removeVoice(note.id) }
  }
}
/// The words, or what is happening instead of them.
private struct VoiceWords: View {
  @Environment(AppModel.self) private var model
  let note: VoiceNote
  var body: some View {
    if let t = note.text { if t.isEmpty { Text("No words, only sound").italic().opacity(0.7) } else { Text(t) } }
    else if model.deaf.contains(note.id) { Text("Could not be written down").italic().opacity(0.7) }
    else { Text("Writing it down…").italic().opacity(0.7) }
  }
}
private struct PlayButton: View {
  @Environment(AppModel.self) private var model
  let note: VoiceNote, size: CGFloat
  var body: some View {
    let on = model.playing == note.id
    Button { model.play(note.id) } label: { Image(systemName: on ? "stop.circle.fill" : "play.circle.fill").font(.system(size: size)).contentShape(Circle()) }
      .buttonStyle(.plain).control("voice.play.\(note.id)", on ? "Stop" : "Play this voice note").help(on ? "Stop" : "Play")
  }
}
private struct Track: View {
  @Environment(AppModel.self) private var model
  let note: VoiceNote
  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .leading) { Capsule().opacity(0.18); Capsule().opacity(0.7).frame(width: g.size.width * (model.playing == note.id ? model.played : 0)) }.frame(height: 3).frame(maxHeight: .infinity)
    }.frame(height: 14).accessibilityHidden(true)
  }
}

/// One note, opened: play it, put its words right, sort it, use it.
struct VoiceView: View {
  @Environment(AppModel.self) private var model
  let id: String
  @State private var text = ""
  @State private var tags = ""
  var body: some View {
    if let v = model.voices.first(where: { $0.id == id }) {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 10) { PlayButton(note: v, size: 28); Track(note: v); Text(Sticky.time(v.seconds)).font(.callout.monospacedDigit()).foregroundStyle(.secondary) }
        if v.text == nil { VoiceWords(note: v).foregroundStyle(.secondary) } else {
          TextField("What was said", text: $text, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(2...10).accessibilityIdentifier("voice.text")
        }
        HStack(spacing: 8) {
          TextField("Tags", text: $tags, prompt: Text("Tags, with commas")).textFieldStyle(.roundedBorder).onSubmit(keep).accessibilityIdentifier("voice.tags")
          if model.sorting.contains(id) { ProgressView().controlSize(.small) } else if v.text?.isEmpty == false { Button("Suggest") { keep(); model.sort(id, in: model.project?.id ?? "", asked: true) }.control("voice.suggest", "Have your assistant suggest tags") }
        }
        HStack {
          Text(v.created.formatted(date: .abbreviated, time: .shortened)).font(.callout).foregroundStyle(.secondary)
          Spacer()
          Button("Remove") { model.removeVoice(id) }.control("voice.remove", "Remove this voice note")
          Button("Insert Below") { keep(); model.insertVoice(id) }.disabled(text.isEmpty).control("voice.insert", "Insert its words below the line")
        }
      }.padding(16).frame(width: 340)
        .onAppear { text = v.text ?? ""; tags = (v.tags ?? []).joined(separator: ", ") }
        .onChange(of: v.text) { _, n in text = n ?? "" }.onChange(of: v.tags) { _, n in tags = (n ?? []).joined(separator: ", ") }
        .onDisappear(perform: keep)
    }
  }
  private func keep() {
    guard let v = model.voices.first(where: { $0.id == id }), v.status == .open else { return }
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines), g = VoiceNote.tidy(tags.split(separator: ",").map(String.init))
    if (v.text != nil && t != v.text) || g != (v.tags ?? []) { model.changeVoice(id) { if $0.text != nil { $0.text = t }; if g != ($0.tags ?? []) { $0.tags = g } } }
  }
}

/// While the writer talks. It stands where the lenses do.
struct SpeakingBar: View {
  @Environment(AppModel.self) private var model
  let speaking: Speaking
  @State private var levels = [Double](repeating: 0, count: 22)
  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "mic.fill").foregroundStyle(.red)
      HStack(spacing: 2) { ForEach(levels.indices, id: \.self) { i in Capsule().fill(.primary.opacity(0.65)).frame(width: 3, height: 4 + 20 * levels[i]) } }.frame(height: 24).accessibilityHidden(true)
      TimelineView(.periodic(from: .now, by: 1)) { t in Text(Sticky.time(max(0, t.date.timeIntervalSince(speaking.began)))).monospacedDigit().foregroundStyle(.secondary) }
      Button("Discard") { model.dropVoice() }.buttonStyle(InGlass()).control("voice.discard", "Throw this recording away")
      Button("Done") { model.finishVoice() }.buttonStyle(InGlass()).fontWeight(.semibold).control("voice.done", "Finish the voice note", "shift+cmd+R")
    }.font(.body).padding(.leading, 16).padding(.trailing, 6).frame(height: 40).floating(Capsule()).padding(.horizontal, 12)
      .task { while !Task.isCancelled { levels.removeFirst(); levels.append(model.recorder.level); try? await Task.sleep(nanoseconds: 70_000_000) } }
      .accessibilityElement(children: .contain).accessibilityLabel("Recording a voice note")
  }
}

/// All voice notes of the piece beside the page, to go through them when looking for ideas.
struct VoiceList: View {
  @Environment(AppModel.self) private var model
  @Environment(Palette.self) private var palette
  var body: some View {
    let tags = model.voiceTags, all = model.openVoices.filter { v in model.voiceTag.map { v.tags?.contains($0) == true } ?? true }.sorted { $0.created > $1.created }
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        if !tags.isEmpty {
          Flow(spacing: 6) { ForEach(tags, id: \.self) { t in
            let on = model.voiceTag == t
            Button { withAnimation(Motion.quick) { model.voiceTag = on ? nil : t } } label: { Text(t).font(.callout.weight(on ? .semibold : .regular)).padding(.horizontal, 10).padding(.vertical, 4).foregroundStyle(Sticky.ink(palette).color).background(Sticky.paper(t, model).color.opacity(on || model.voiceTag == nil ? 1 : 0.45), in: Capsule()).overlay { if on || palette.paper == .onebit { Capsule().stroke(Sticky.ink(palette).color.opacity(0.7), lineWidth: on ? 1.5 : 0.5) } } }
              .buttonStyle(.plain).control("voice.tag.\(t)", on ? "Show every voice note" : "Show only \(t)").accessibilityAddTraits(on ? .isSelected : [])
          } }
        }
        ForEach(all) { v in Row(note: v).transition(.opacity) }
        if all.isEmpty {
          VStack(alignment: .leading, spacing: 8) {
            Text("Say it before it’s gone").font(.headline)
            Text("Press ⇧⌘R, talk, and press it again. The note sticks beside the line you were on, with your words written down.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }.font(.body)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
    }
    .safeAreaInset(edge: .bottom) { if model.speaking == nil { Button { model.toggleVoice() } label: { Label("Record", systemImage: "mic") }.quietButton().padding(.bottom, 14).control("voice.record.list", "Record a voice note", "shift+cmd+R") } }
    .accessibilityElement(children: .contain).accessibilityIdentifier("voice.list").accessibilityLabel("Voice notes")
  }
  private struct Row: View {
    @Environment(AppModel.self) private var model
    @Environment(Palette.self) private var palette
    let note: VoiceNote
    var body: some View {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) { PlayButton(note: note, size: 22); Track(note: note); Text(Sticky.time(note.seconds)).font(.caption.monospacedDigit()).opacity(0.7) }
        Button { if note.quote.isEmpty { model.editor.center(min(model.voiceAt[note.id] ?? 0, model.editor.length)) } else { model.showWords(note.quote) } } label: {
          VStack(alignment: .leading, spacing: 5) { VoiceWords(note: note).multilineTextAlignment(.leading); if let t = note.tags, !t.isEmpty { Text(t.joined(separator: " · ")).font(.caption.weight(.semibold)).opacity(0.75) } }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).control("voice.show.\(note.id)", "Show where this was said").help("Show where this was said")
      }.font(.body).padding(11).foregroundStyle(Sticky.ink(palette).color)
        .background(Sticky.paper(note.tags?.first, model).color, in: RoundedRectangle(cornerRadius: palette.paper == .onebit ? 0 : 6, style: .continuous))
        .overlay { if palette.paper == .onebit || Palette.strong { Rectangle().stroke(Sticky.ink(palette).color, lineWidth: 1) } }
        .contextMenu { VoiceMenu(note: note) }
    }
  }
}
