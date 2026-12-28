import ATCore
import SwiftUI

/// The dictionary's card: the word, how it sounds, what it means, and other words nearby.
struct WordView: View {
  @Environment(AppModel.self) private var model
  let word: WordCard
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Text(word.entry?.word ?? word.shown).font(model.palette.paper.voice(26)).lineLimit(1)
        if let s = word.entry?.sound { Text(s).font(.body).foregroundStyle(.secondary).lineLimit(1) }
        Spacer(minLength: 8)
        Button { model.closeWord() } label: { Image.named("xmark", "Close").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }.buttonStyle(InGlass(pad: 8)).control("card.close", "Close", "esc")
      }.padding(.leading, 20).padding(.trailing, 10).padding(.top, 12)
      let words = meanings.padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 14)
      ViewThatFits(in: .vertical) { words; ScrollView { words } }
      if word.differs || more {
        HStack(spacing: 2) {
          if word.differs { Button("Use This Word") { model.useWord() }.buttonStyle(InGlass()).control("word.use", "Use this word in the draft") }
          if more { Button("More") { withAnimation(Motion.quick) { model.word?.all = true }; model.keepWord() }.buttonStyle(InGlass()).control("word.more", "More meanings") }
          Spacer()
        }.font(.body.weight(.medium)).padding(.horizontal, 10).padding(.bottom, 10)
      }
    }
    .floating(RoundedRectangle(cornerRadius: 22, style: .continuous))
    .onHover { model.cardHovered = $0 }
    .accessibilityElement(children: .contain).accessibilityLabel("Dictionary")
  }
  private var senses: [WordSense] { word.entry?.senses ?? [] }
  private var more: Bool { !word.all && senses.count > shown.count }
  private var shown: [WordSense] { word.all ? senses : Array(senses.prefix(3)) }
  @ViewBuilder private var meanings: some View {
    if word.entry != nil {
      VStack(alignment: .leading, spacing: 12) {
        ForEach(parts, id: \.0) { part, list in
          VStack(alignment: .leading, spacing: 8) {
            Text(part).font(.subheadline).foregroundStyle(.secondary)
            ForEach(Array(list.enumerated()), id: \.offset) { _, s in
              VStack(alignment: .leading, spacing: 3) {
                Text(s.meaning.capitalizedFirst).font(.body)
                if let e = s.examples.first { Text("“\(e)”").font(.callout).foregroundStyle(.secondary) }
                if !s.synonyms.isEmpty { WordFlow(spacing: 12, line: 3) { ForEach(s.synonyms.prefix(6), id: \.self) { w in Button(w) { model.lookUp(w) }.buttonStyle(.link).font(.callout).accessibilityHint("Looks this word up") } } }
              }.fixedSize(horizontal: false, vertical: true)
            }
          }
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    } else if let t = word.system {
      Text(t).font(.body).lineLimit(word.all ? nil : 14).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    } else { Text("Not in the dictionary").font(.body).foregroundStyle(.secondary) }
  }
  private var parts: [(String, [WordSense])] {
    var out: [(String, [WordSense])] = []
    for s in shown { if let i = out.firstIndex(where: { $0.0 == s.part }) { out[i].1.append(s) } else { out.append((s.part, [s])) } }
    return out
  }
}

/// Words side by side, wrapping like text.
struct WordFlow: Layout {
  var spacing: CGFloat, line: CGFloat
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? 400, subviews).size }
  func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (v, p) in zip(subviews, place(b.width, subviews).at) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
  }
  private func place(_ width: CGFloat, _ v: Subviews) -> (at: [CGPoint], size: CGSize) {
    var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0, out: [CGPoint] = [], far: CGFloat = 0
    for s in v.map({ $0.sizeThatFits(.unspecified) }) {
      if x > 0, x + s.width > width { x = 0; y += h + line; h = 0 }
      out.append(CGPoint(x: x, y: y)); x += s.width + spacing; h = max(h, s.height); far = max(far, x - spacing)
    }
    return (out, CGSize(width: min(width, far), height: y + h))
  }
}
