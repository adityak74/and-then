import ATCore
import SwiftUI

/// What is folded open in the panel. Kept apart from the story, and from the views so that it survives moving around.
@MainActor final class StoryPanel: ObservableObject {
  @Published var quotes: Set<String> = []
  @Published var ideas: Set<String> = []               // elements whose possibilities were asked for; "" is the whole piece
  @Published var words = ""
  @Published var editing: String?                      // an entry, or "name" or "line" of the element on show
  @Published var answered = false
  @Published var aside = false
  @Published var gone = false
  @Published var allQuestions = false
  @Published var adding: StoryElement.Kind?
  func edit(_ what: String, _ text: String) { words = text; editing = what }
}

/// The Story inspector: who is in the piece, where, what has happened and what is still open.
public struct StoryView: View {
  @ObservedObject var model: StoryModel
  @StateObject private var panel: StoryPanel
  @Environment(\.accessibilityReduceMotion) private var still
  let show: (String) -> Void

  /// `show` scrolls the draft to a quote.
  public init(model: StoryModel, show: @escaping (String) -> Void) { self.init(model: model, panel: StoryPanel(), show: show) }
  init(model: StoryModel, panel: @autoclosure @escaping () -> StoryPanel, show: @escaping (String) -> Void) {
    self.model = model; self.show = show; _panel = StateObject(wrappedValue: panel())
  }

  public var body: some View {
    ZStack {
      if let e = model.element(model.selection), e.call != .dismissed {
        ElementPage(model: model, panel: panel, element: e, show: show).id(e.id).transition(still ? .opacity : .move(edge: .trailing).combined(with: .opacity))
      } else {
        Overview(model: model, panel: panel, show: show).transition(still ? .opacity : .move(edge: .leading).combined(with: .opacity))
      }
    }
    .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
    .clipped()
    .animation(still ? nil : .snappy(duration: 0.28), value: model.selection)
    .safeAreaInset(edge: .bottom, spacing: 0) { StatusLine(model: model) }
    .onChange(of: model.selection) { panel.editing = nil }
    .accessibilityElement(children: .contain).accessibilityIdentifier("story.panel").accessibilityLabel("Story")
  }
}

/// The single quiet line at the foot of the page. Shows itself when something is noticed and leaves by itself.
public struct StoryNotice: View {
  @ObservedObject var model: StoryModel
  let open: () -> Void
  /// `open` brings the Story inspector forward; the element is already chosen.
  public init(model: StoryModel, open: @escaping () -> Void) { self.model = model; self.open = open }
  public var body: some View {
    ZStack {
      if let n = model.notice {
        Button { model.selection = n.element; model.notice = nil; open() } label: {
          Text(n.text).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).transition(.opacity)
        .accessibilityIdentifier("story.notice").accessibilityLabel("Noticed: \(n.text). Opens the story.")
      }
    }
    .animation(.easeInOut(duration: 0.4), value: model.notice)
  }
}

// MARK: Overview

private struct Overview: View {
  @ObservedObject var model: StoryModel
  @ObservedObject var panel: StoryPanel
  let show: (String) -> Void
  private var article: Bool { model.project.kind == .article }

  var body: some View {
    let live = model.cast, held = live.filter { !model.isGone($0) }, gone = live.filter { model.isGone($0) }
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 26) {
        HStack {
          Text("Story").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
          Spacer()
          Menu {
            ForEach(StoryElement.Kind.allCases, id: \.self) { k in Button("New \(k.title(article))") { panel.words = ""; panel.adding = k } }
          } label: { Image(systemName: "plus").imageScale(.large) }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(.secondary)
          .help("Add a person, place or thing").accessibilityIdentifier("story.add").accessibilityLabel("Add to the story")
        }
        if let k = panel.adding {
          TextField("Name", text: $panel.words).textFieldStyle(.roundedBorder)
            .onSubmit { model.selection = model.addElement(k, name: panel.words); panel.adding = nil }
            .onExitCommand { panel.adding = nil }
            .accessibilityIdentifier("story.add.name").accessibilityLabel("Name of the new \(k.title(article))")
        }
        if model.isEmpty { Empty(model: model) } else {
          if model.unreadWords > 400, model.activity == .idle { Unread(model: model) }
          ForEach(StoryElement.Kind.allCases, id: \.self) { k in
            let some = held.filter { $0.kind == k }
            if !some.isEmpty { Part(k.plural(article)) { ForEach(some) { ElementRow(model: model, element: $0) } } }
          }
          events
          questions
          if !model.liveClashes.isEmpty { Part("Doesn’t Agree") { ForEach(model.liveClashes) { ClashRow(model: model, clash: $0, show: show) } } }
          mentor
          if !gone.isEmpty { Fold("No Longer on the Page", id: "gone", isOpen: $panel.gone) { ForEach(gone) { ElementRow(model: model, element: $0) } } }
          putAside
        }
      }
      .padding(.horizontal, 20).padding(.vertical, 18)
    }
  }

  @ViewBuilder private var events: some View {
    let list = model.sortedEvents
    if !list.isEmpty {
      Part(article ? "What Happened" : "Events") {
        Timeline(model: model, panel: panel, entries: list.map(\.entry), when: Dictionary(list.map { ($0.entry.id, $0.when) }) { a, _ in a }, show: show)
      }
    }
  }
  @ViewBuilder private var questions: some View {
    let open = model.openQuestions, done = model.answeredQuestions, some = panel.allQuestions ? open : Array(open.prefix(6))
    if !open.isEmpty || !done.isEmpty {
      Part("Open Questions") {
        if open.isEmpty { Text("Nothing is open.").foregroundStyle(.secondary) }
        ForEach(some, id: \.entry.id) { q in EntryRow(model: model, panel: panel, entry: q.entry, about: q.about, known: "Unanswered", show: show) }
        if open.count > some.count {
          Button("Show All \(open.count)") { panel.allQuestions = true }.buttonStyle(.link).accessibilityIdentifier("story.questions.all")
        }
        if !done.isEmpty {
          Fold("Answered", id: "answered", isOpen: $panel.answered, small: true) {
            ForEach(done, id: \.entry.id) { q in EntryRow(model: model, panel: panel, entry: q.entry, about: q.about, known: "Answered", show: show) }
          }
        }
      }
    }
    let notes = model.pieceNotes
    if !notes.isEmpty { Part("The Whole Piece") { ForEach(notes) { EntryRow(model: model, panel: panel, entry: $0, show: show) } } }
    let ideas = model.ideas(about: nil)
    if panel.ideas.contains(""), !ideas.isEmpty { Part("Possibilities") { ForEach(ideas) { EntryRow(model: model, panel: panel, entry: $0, show: show) } } }
  }
  private var mentor: some View {
    let works = model.memory.threads.filter { $0.isWorking && $0.call != .dismissed && $0.onPage }.suffix(2), ask = model.mentorQuestion
    return Part("Second Reader") {
      if works.isEmpty, ask == nil {
        Text("What is working, one question, and anything that doesn’t agree.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      ForEach(Array(works)) { w in
        VStack(alignment: .leading, spacing: 6) {
          QuoteButton(words: w.quote, id: w.id, show: show)
          Text(w.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }.padding(.bottom, 4)
      }
      if let ask { EntryRow(model: model, panel: panel, entry: ask, when: "One question", known: "Unanswered", show: show) }
      HStack(spacing: 14) {
        Button(works.isEmpty && ask == nil ? "Ask for a Reading" : "Read Again") { model.askMentor() }
          .accessibilityIdentifier("story.mentor.ask").accessibilityLabel(works.isEmpty && ask == nil ? "Ask for a reading" : "Read the draft again")
        Button("Possibilities") { if model.ideas(about: nil).isEmpty { model.askPossibilities() }; panel.ideas.insert("") }
          .accessibilityIdentifier("story.ideas").accessibilityLabel("Ask for possibilities for the whole piece")
      }
      .controlSize(.small).disabled(model.activity != .idle).padding(.top, 2)
    }
  }
  @ViewBuilder private var putAside: some View {
    let elements = model.memory.elements.filter { $0.call == .dismissed && $0.mergedInto == nil }
    let entries = model.memory.allEntries.filter { $0.call == .dismissed }
    if !elements.isEmpty || !entries.isEmpty {
      Fold("Put Aside", id: "aside", isOpen: $panel.aside) {
        ForEach(elements) { e in back(e.name, e.id) }
        ForEach(entries) { e in back(e.text, e.id) }
      }
    }
  }
  private func back(_ text: String, _ id: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(text).foregroundStyle(.secondary).lineLimit(3)
      Spacer(minLength: 12)
      Button("Bring Back") { model.restore(id) }.buttonStyle(.link).font(.subheadline).fixedSize()
        .accessibilityIdentifier("story.restore.\(id)").accessibilityLabel("Bring back: \(text)")
    }
  }
}

private struct Empty: View {
  @ObservedObject var model: StoryModel
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if model.unreadWords > 400, model.activity == .idle { Unread(model: model) } else {
        Text(model.project.kind == .article ? "Keep writing. The people, claims and open questions in your piece will gather here." : "Keep writing. The people, places and open questions in your story will gather here.")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
private struct Unread: View {
  @ObservedObject var model: StoryModel
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("\(model.unreadWords.formatted()) words here haven’t been read yet.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Button("Read the Draft") { model.catchUp() }.accessibilityIdentifier("story.catchup").accessibilityLabel("Read the whole draft")
    }
  }
}

private struct ElementRow: View {
  @ObservedObject var model: StoryModel
  let element: StoryElement
  var body: some View {
    Button { model.selection = element.id } label: {
      HStack(alignment: .center, spacing: 11) {
        Medallion(element: element, size: 32)
        VStack(alignment: .leading, spacing: 2) {
          Text(element.name).fontWeight(.medium).lineLimit(1)
          if !element.shownLine.isEmpty { Text(element.shownLine).font(.subheadline).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }
        }
        Spacer(minLength: 6)
        Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .contextMenu {
      if !element.isKept { Button("Keep") { model.keep(element.id) } }
      Button("Put Aside") { model.putAside(element.id) }
    }
    .accessibilityIdentifier("story.element.\(element.id)")
    .accessibilityLabel("\(element.name). \(element.shownLine)\(element.isKept ? "" : " Not kept yet.")")
  }
}

private struct ClashRow: View {
  @ObservedObject var model: StoryModel
  let clash: StoryClash
  let show: (String) -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(clash.text).fixedSize(horizontal: false, vertical: true)
      QuoteButton(words: clash.first, id: clash.id + ".first", show: show)
      QuoteButton(words: clash.second, id: clash.id + ".second", show: show)
      Button("It’s Intended") { model.dismiss(clash.id) }.controlSize(.small)
        .accessibilityIdentifier("story.clash.dismiss.\(clash.id)").accessibilityLabel("This is intended: \(clash.text)")
    }
    .padding(.bottom, 6)
  }
}

// MARK: One element

private struct ElementPage: View {
  @ObservedObject var model: StoryModel
  @ObservedObject var panel: StoryPanel
  let element: StoryElement
  let show: (String) -> Void
  @State private var merging: StoryElement?
  @State private var addition = ""
  @State private var kind = StoryModel.Addition.fact

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 26) {
        HStack {
          Button { model.selection = nil } label: { HStack(spacing: 3) { Image(systemName: "chevron.backward").fontWeight(.semibold); Text("Story") }.contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.tint).keyboardShortcut("[", modifiers: .command)
            .accessibilityIdentifier("story.back").accessibilityLabel("Back to the story")
          Spacer()
          menu
        }
        header
        ForEach(model.sameAs(element)) { same($0) }
        let ties = model.relations(of: element)
        if !ties.isEmpty { Part("Relationships") { RelationPicture(model: model, element: element, ties: ties) } }
        let list = model.timeline(of: element)
        Part("History") {
          Timeline(model: model, panel: panel, entries: list, when: [:], show: show)
          add
        }
        possibilities
      }
      .padding(.horizontal, 20).padding(.vertical, 18)
    }
    .confirmationDialog("Merge “\(element.name)” into “\(merging?.name ?? "")”?", isPresented: Binding { merging != nil } set: { if !$0 { merging = nil } }) {
      Button("Merge") { if let m = merging { model.merge(element.id, into: m.id) } }.accessibilityIdentifier("story.merge.confirm")
    } message: { Text("Everything known about both comes together under one name. This can’t be undone.") }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center, spacing: 14) {
        Medallion(element: element, size: 52)
        VStack(alignment: .leading, spacing: 3) {
          if panel.editing == "name" { Field("Name", panel, id: "story.name.field") { model.rename(element.id, to: $0) } }
          else { Text(element.name).font(.title2.weight(.semibold)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader) }
          if panel.editing == "line" { Field("Description", panel, id: "story.line.field") { model.describe(element.id, as: $0) } }
          else if !element.shownLine.isEmpty { Text(element.shownLine).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
      }
      if !element.aliases.isEmpty {
        Text("Also \(element.aliases.formatted(.list(type: .and)))").font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
      }
      if !element.isKept {
        HStack(spacing: 8) {
          Button("Keep") { model.keep(element.id) }.accessibilityIdentifier("story.keep").accessibilityLabel("Keep \(element.name)")
          Button("Put Aside") { model.putAside(element.id) }.accessibilityIdentifier("story.aside").accessibilityLabel("Put \(element.name) aside")
        }
      }
    }
  }
  private var menu: some View {
    Menu {
      Button("Rename…") { panel.edit("name", element.name) }
      Button("Edit Description…") { panel.edit("line", element.shownLine) }
      let others = model.cast.filter { $0.id != element.id && $0.kind == element.kind }
      if !others.isEmpty { Menu("Merge Into") { ForEach(others) { o in Button(o.name) { merging = o } } } }
      Divider()
      if !element.isKept { Button("Keep") { model.keep(element.id) } }
      Button("Put Aside") { model.putAside(element.id) }
    } label: { Image(systemName: "ellipsis.circle").imageScale(.large) }
    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(.secondary)
    .accessibilityIdentifier("story.more").accessibilityLabel("More for \(element.name)")
  }
  private func same(_ l: StoryLink) -> some View {
    let other = model.element(l.from == element.id ? l.to : l.from)?.name ?? ""
    return VStack(alignment: .leading, spacing: 8) {
      Text("Perhaps the same as \(other)").fontWeight(.medium)
      Text(l.entry.text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      QuoteButton(words: l.entry.quote, id: l.id, show: show)
      HStack(spacing: 8) {
        Button("Same") { model.confirm(l.entry.id) }.accessibilityIdentifier("story.same.yes").accessibilityLabel("\(element.name) and \(other) are the same")
        Button("Not the Same") { model.dismiss(l.entry.id) }.accessibilityIdentifier("story.same.no").accessibilityLabel("\(element.name) and \(other) are not the same")
      }.controlSize(.small)
    }
  }
  private var add: some View {
    HStack(spacing: 8) {
      TextField(kind == .question ? "Add a question" : kind == .look ? "Add how it looks" : "Add something you know", text: $addition)
        .textFieldStyle(.roundedBorder).onSubmit { model.add(addition, as: kind, to: element.id); addition = "" }
        .accessibilityIdentifier("story.add.text").accessibilityLabel("Add to \(element.name)")
      Picker("Kind", selection: $kind) {
        Text("Fact").tag(StoryModel.Addition.fact); Text("Look").tag(StoryModel.Addition.look); Text("Question").tag(StoryModel.Addition.question)
      }
      .labelsHidden().fixedSize().accessibilityIdentifier("story.add.kind").accessibilityLabel("Kind of addition")
    }
    .padding(.top, 6)
  }
  @ViewBuilder private var possibilities: some View {
    let ideas = model.ideas(about: element.id)
    if panel.ideas.contains(element.id) {
      Part("Possibilities") {
        ForEach(ideas) { EntryRow(model: model, panel: panel, entry: $0, show: show) }
        Button(ideas.isEmpty ? "Ask Again" : "Three More") { model.askPossibilities(about: element.id) }.controlSize(.small).disabled(model.activity != .idle)
          .accessibilityIdentifier("story.ideas.more").accessibilityLabel("Ask for more possibilities")
      }
    } else {
      Button("Show Possibilities") { panel.ideas.insert(element.id); if ideas.isEmpty { model.askPossibilities(about: element.id) } }
        .buttonStyle(.link).accessibilityIdentifier("story.ideas").accessibilityLabel("Show possibilities for \(element.name)")
    }
  }
}

/// The element above, those it is tied to below, one line each. A guess hangs on a dashed line.
private struct RelationPicture: View {
  @ObservedObject var model: StoryModel
  let element: StoryElement
  let ties: [StoryModel.Tie]
  @Environment(\.colorSchemeContrast) private var contrast
  @ScaledMetric(relativeTo: .body) private var dot: CGFloat = 28

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 10) { Medallion(element: element, size: dot); Text(element.name).fontWeight(.medium) }.accessibilityHidden(true)
      ForEach(Array(ties.enumerated()), id: \.element.id) { i, t in
        Button { model.selection = t.other.id } label: {
          HStack(alignment: .top, spacing: 10) {
            Medallion(element: t.other, size: dot)
            VStack(alignment: .leading, spacing: 1) {
              Text(t.other.name).fontWeight(.medium).lineLimit(1)
              (Text(t.isCertain ? "" : "Perhaps. ").fontWeight(.medium) + Text(t.text)).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
            }.padding(.top, 5)
            Spacer(minLength: 0)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.leading, dot + 10).padding(.top, 12)
        .background(alignment: .topLeading) {
          ZStack {
            if i < ties.count - 1 { Line().stroke(ink, style: StrokeStyle(lineWidth: 1)) }
            Elbow(drop: 12 + dot / 2, isLast: i == ties.count - 1).stroke(ink, style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: t.isCertain ? [] : [3, 3]))
          }
          .padding(.leading, dot / 2).frame(width: dot + 6)
          .accessibilityHidden(true)
        }
        .accessibilityIdentifier("story.relation.\(t.other.id)").accessibilityLabel("\(t.other.name). \(t.isCertain ? "" : "Perhaps. ")\(t.text)")
      }
    }
  }
  private var ink: Color { contrast == .increased ? .primary : Color(nsColor: .tertiaryLabelColor) }
  private struct Line: Shape { func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: r.minX, y: r.minY)); $0.addLine(to: CGPoint(x: r.minX, y: r.maxY)) } } }
  private struct Elbow: Shape {
    var drop: CGFloat, isLast: Bool
    func path(in r: CGRect) -> Path {
      Path { p in
        p.move(to: CGPoint(x: r.minX, y: isLast ? r.minY : drop - 8)); p.addLine(to: CGPoint(x: r.minX, y: drop - 8))
        p.addQuadCurve(to: CGPoint(x: r.minX + 8, y: drop), control: CGPoint(x: r.minX, y: drop)); p.addLine(to: CGPoint(x: r.maxX, y: drop))
      }
    }
  }
}

// MARK: Entries

/// Entries in the order of the draft, under the chapter they come from.
private struct Timeline: View {
  @ObservedObject var model: StoryModel
  @ObservedObject var panel: StoryPanel
  let entries: [StoryEntry], when: [String: String]
  let show: (String) -> Void
  var body: some View {
    let many = Set(entries.map(\.chapter)).count > 1
    VStack(alignment: .leading, spacing: 14) {
      ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
        if many, model.places[e.id] != nil, let title = model.chapterTitle(e.chapter), !entries[..<i].contains(where: { $0.chapter == e.chapter && model.places[$0.id] != nil }) {
          Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).padding(.top, i == 0 ? 0 : 6).accessibilityAddTraits(.isHeader)
        }
        EntryRow(model: model, panel: panel, entry: e, when: when[e.id] ?? "", show: show)
      }
    }
  }
}

/// One statement. Its mark and its words say how sure it is; colour only repeats it.
private struct EntryRow: View {
  @ObservedObject var model: StoryModel
  @ObservedObject var panel: StoryPanel
  let entry: StoryEntry
  var about: StoryElement?
  var when = ""
  var known = ""                                       // what the section title already says
  let show: (String) -> Void
  @ScaledMetric(relativeTo: .body) private var gutter: CGFloat = 16
  @Environment(\.colorSchemeContrast) private var contrast

  private var answer: StoryEntry? { model.answer(to: entry.id) }
  private var isGuess: Bool { entry.standing == .inferred && !entry.isCanon && answer == nil }
  private var isIdea: Bool { entry.standing == .possible && entry.call != .confirmed }
  private var label: String {
    if !entry.onPage, !entry.isOwned { return "No longer on the page" }
    if entry.isWriters { return entry.standing == .open ? (answer == nil ? "Your question" : "You asked") : "In your words" }
    if entry.standing == .open { return answer == nil ? "Unanswered" : "Answered" }
    if entry.call == .confirmed { return entry.standing == .possible ? "You adopted this" : entry.standing == .inferred ? "You confirmed this" : "" }
    if answer != nil { return "First a guess" }
    return isGuess ? "Perhaps" : isIdea ? "Only an idea" : ""
  }
  private var agent: String { ["claude", "codex", "custom", StoryEntry.writer].contains(entry.author) ? "" : entry.author }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      mark.frame(width: gutter)
      VStack(alignment: .leading, spacing: 5) {
        let caption = [about?.name ?? "", label == known ? "" : label, when == model.chapterTitle(entry.chapter) ? "" : when, agent.isEmpty ? "" : "from \(agent)"].filter { !$0.isEmpty }.joined(separator: " · ")
        if !caption.isEmpty { Text(caption).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        if panel.editing == entry.id { Field("Text", panel, id: "story.entry.field") { model.edit(entry.id, text: $0) } } else {
          Button(action: toggle) {
            Text(entry.text).foregroundStyle(contrast != .increased && (isGuess || isIdea || !entry.holdsOrAsks || (answer != nil && entry.standing != .open)) ? .secondary : .primary)
              .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }
          .buttonStyle(.plain).allowsHitTesting(!entry.quote.isEmpty).focusable(!entry.quote.isEmpty)      // not disabled: that would fade the writer's own words
          .help(entry.quote.isEmpty ? "" : panel.quotes.contains(entry.id) ? "Hide the words this rests on" : "Show the words this rests on")
          .accessibilityIdentifier("story.entry.\(entry.id)").accessibilityLabel("\(label.isEmpty ? "" : label + ". ")\(entry.text)")
          .accessibilityHint(entry.quote.isEmpty ? "" : "Shows the words this rests on")
        }
        if panel.quotes.contains(entry.id), !entry.quote.isEmpty { QuoteButton(words: entry.quote, id: entry.id, isGone: !entry.onPage, show: show) }
        if let answer {
          Button { panel.quotes.formSymmetricDifference([answer.id]) } label: {
            Text(answer.text).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityIdentifier("story.entry.\(answer.id)").accessibilityLabel("Answer. \(answer.text)")
          if panel.quotes.contains(answer.id) { QuoteButton(words: answer.quote, id: answer.id, show: show) }
        }
        if isGuess || isIdea {
          HStack(spacing: 8) {
            Button(isIdea ? "Adopt" : "Confirm") { model.confirm(entry.id) }.accessibilityIdentifier("story.confirm.\(entry.id)").accessibilityLabel("\(isIdea ? "Adopt" : "Confirm"): \(entry.text)")
            Button("Dismiss") { model.dismiss(entry.id) }.accessibilityIdentifier("story.dismiss.\(entry.id)").accessibilityLabel("Dismiss: \(entry.text)")
          }.controlSize(.small).padding(.top, 1)
        }
      }
    }
    .contextMenu {
      if !entry.quote.isEmpty { Button("Show in Draft") { show(entry.quote) }.disabled(!entry.onPage) }
      if let about { Button("Open \(about.name)") { model.selection = about.id } }
      Button("Edit…") { panel.edit(entry.id, entry.text) }
      Divider()
      Button("Dismiss") { model.dismiss(entry.id) }
    }
  }
  private func toggle() { panel.quotes.formSymmetricDifference([entry.id]) }

  @ViewBuilder private var mark: some View {
    if entry.standing == .open { Image(systemName: answer == nil ? "questionmark" : "checkmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true) }
    else if isGuess || isIdea || answer != nil { Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [2, 1.6])).frame(width: 8, height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] }.accessibilityHidden(true) }
    else if entry.isOwned { Image(systemName: "checkmark").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true) }
    else { Circle().fill(.secondary).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }.accessibilityHidden(true) }
  }
}
private extension StoryEntry { var holdsOrAsks: Bool { onPage || isOwned } }

/// The writer's own words. Clicking goes to where they stand.
private struct QuoteButton: View {
  let words: String, id: String
  var isGone = false
  let show: (String) -> Void
  /// The app's own typeface, once the app has registered it.
  private static let face: Font = NSFont(name: "AndThen-Regular", size: 14) == nil ? .system(.callout, design: .serif) : .custom("AndThen-Regular", size: 14, relativeTo: .callout)
  var body: some View {
    if !words.isEmpty {
      Button { show(words) } label: {
        Text(words).font(Self.face).foregroundStyle(isGone ? .secondary : .primary).fixedSize(horizontal: false, vertical: true)
          .multilineTextAlignment(.leading).padding(.leading, 10)
          .overlay(alignment: .leading) { Capsule().fill(.tertiary).frame(width: 2) }.contentShape(Rectangle())
      }
      .buttonStyle(.plain).allowsHitTesting(!isGone).focusable(!isGone).help(isGone ? "These words are no longer in the draft" : "Show in draft")
      .accessibilityIdentifier("story.quote.\(id)").accessibilityLabel("Quote: \(words)").accessibilityHint("Shows this place in the draft")
    }
  }
}

// MARK: Small parts

private struct Part<Content: View>: View {
  let title: String, content: Content
  init(_ title: String, @ViewBuilder _ content: () -> Content) { self.title = title; self.content = content() }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(.headline).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
      content
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
private struct Fold<Content: View>: View {
  let title: String, id: String
  @Binding var isOpen: Bool
  var small = false
  let content: Content
  init(_ title: String, id: String, isOpen: Binding<Bool>, small: Bool = false, @ViewBuilder _ content: () -> Content) { self.title = title; self.id = id; _isOpen = isOpen; self.small = small; self.content = content() }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Button { isOpen.toggle() } label: {
        HStack(spacing: 5) {
          Text(title).font(small ? .subheadline : .headline).foregroundStyle(.secondary)
          Image(systemName: "chevron.forward").font(.caption2.weight(.bold)).foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0))
        }.contentShape(Rectangle())
      }
      .buttonStyle(.plain).accessibilityIdentifier("story.fold.\(id)").accessibilityLabel(title).accessibilityValue(isOpen ? "Open" : "Closed")
      if isOpen { content }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
private struct Field: View {
  let title: String, id: String, done: (String) -> Void
  @ObservedObject var panel: StoryPanel
  @FocusState private var focused: Bool
  init(_ title: String, _ panel: StoryPanel, id: String, done: @escaping (String) -> Void) { self.title = title; self.panel = panel; self.id = id; self.done = done }
  var body: some View {
    TextField(title, text: $panel.words, axis: .vertical).textFieldStyle(.roundedBorder).focused($focused)
      .onSubmit { let w = panel.words; panel.editing = nil; done(w) }.onExitCommand { panel.editing = nil }.onAppear { focused = true }
      .accessibilityIdentifier(id).accessibilityLabel(title)
  }
}

/// A person's initials, or a plain symbol. The outline is dashed until the writer keeps it.
private struct Medallion: View {
  let element: StoryElement, size: CGFloat
  @Environment(\.colorSchemeContrast) private var contrast
  var body: some View {
    ZStack {
      Circle().fill(.quaternary.opacity(element.isKept ? 1 : 0.45))
      Circle().strokeBorder(contrast == .increased ? Color.primary : Color(nsColor: .tertiaryLabelColor), style: StrokeStyle(lineWidth: 1, dash: element.isKept ? [] : [2.5, 2.5]))
      if let i = initials { Text(i).font(.system(size: size * 0.38, weight: .medium, design: .rounded)).foregroundStyle(.secondary) }
      else { Image(systemName: symbol).font(.system(size: size * 0.4, weight: .medium)).foregroundStyle(.secondary) }
    }
    .frame(width: size, height: size).accessibilityHidden(true)
  }
  private var symbol: String { switch element.kind { case .person: return "person.fill"; case .place: return "mappin"; case .thing: return "shippingbox"; case .idea: return "text.quote" } }
  /// Only for names. "Unknown woman" and other descriptions get the plain figure.
  private var initials: String? {
    guard element.kind == .person else { return nil }
    let words = element.name.split(separator: " ").filter { $0.first?.isLetter == true }
    guard !words.isEmpty, words.count <= 3, words.allSatisfy({ let c = $0.first!; return c.isUppercase || String(c).uppercased() == String(c).lowercased() }) else { return nil }
    let latin = StoryMerge.hasCapitals(element.name)
    if !latin, words.count > 2 { return nil }
    return latin ? String([words.first!, words.last!].prefix(words.count).map { $0.first! }).uppercased() : String(words[0].first!)
  }
}

private struct StatusLine: View {
  @ObservedObject var model: StoryModel
  var body: some View {
    if let (text, part) = state {
      HStack(spacing: 10) {
        if let part { ProgressView(value: part).controlSize(.small).frame(width: 70).accessibilityLabel("Reading the draft") }
        Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        if part != nil || model.activity == .thinking { Button("Stop") { model.stop() }.controlSize(.small).accessibilityIdentifier("story.stop").accessibilityLabel("Stop reading") }
        else if model.activity == .idle, model.problem != nil { Button("Try Again") { model.tryAgain() }.controlSize(.small).accessibilityIdentifier("story.retry").accessibilityLabel("Try reading again") }
      }
      .padding(.horizontal, 20).padding(.vertical, 10).background(.bar)
      .accessibilityElement(children: .contain).accessibilityIdentifier("story.status")
    }
  }
  private var state: (String, Double?)? {
    switch model.activity {
    case .catchingUp(let done): return ("Reading", done)
    case .thinking: return ("Thinking", nil)
    case .reading: return nil                             // reading along is not worth a word
    case .idle: return model.problem.map { ($0, nil) }
    }
  }
}

private extension StoryElement.Kind {
  func title(_ article: Bool) -> String { switch self { case .person: return "Person"; case .place: return "Place"; case .thing: return article ? "Thing or Source" : "Thing"; case .idea: return article ? "Claim" : "Idea" } }
  func plural(_ article: Bool) -> String { switch self { case .person: return "People"; case .place: return "Places"; case .thing: return article ? "Things and Sources" : "Things"; case .idea: return article ? "Claims" : "Ideas" } }
}

// MARK: What the panel shows

extension StoryModel {
  struct Tie: Identifiable { var id: String, other: StoryElement, text: String, isCertain: Bool }

  var isEmpty: Bool { !memory.elements.contains { $0.call != .dismissed } && memory.threads.isEmpty && memory.events.isEmpty }
  /// Everyone and everything, in the order they enter the draft.
  var cast: [StoryElement] {
    let live = memory.elements.filter { $0.call != .dismissed }
    let first = live.map { e in e.entries.compactMap { places[$0.id] }.min() ?? Int.max }
    return zip(live, first).enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
  }
  /// Nothing it rested on is still on the page, and the writer has not kept it.
  func isGone(_ e: StoryElement) -> Bool { !e.isKept && !e.entries.isEmpty && !e.entries.contains { $0.onPage || $0.isOwned } }
  func answer(to id: String) -> StoryEntry? { memory.allEntries.last { $0.answers == id && $0.holds } }

  typealias Question = (entry: StoryEntry, about: StoryElement?)
  private var questions: [Question] {
    let all: [Question] = memory.elements.filter { $0.call != .dismissed }.flatMap { e in e.entries.map { ($0, e) } } + memory.threads.filter { !$0.isMentorQuestion || $0.isOwned }.map { ($0, nil) }
    let some = all.filter { $0.entry.standing == .open && $0.entry.call != .dismissed && ($0.entry.onPage || $0.entry.isOwned) }
    let by = Dictionary(some.map { ($0.entry.id, $0) }) { a, _ in a }
    return ordered(some.filter { $0.about == nil }.map(\.entry)).compactMap { by[$0.id] } + ordered(some.filter { $0.about != nil }.map(\.entry)).compactMap { by[$0.id] }
  }
  var openQuestions: [Question] { questions.filter { answer(to: $0.entry.id) == nil } }
  var answeredQuestions: [Question] { questions.filter { answer(to: $0.entry.id) != nil } }
  var mentorQuestion: StoryEntry? { memory.threads.last { $0.isMentorQuestion && $0.call == .none } }
  var pieceNotes: [StoryEntry] { ordered(memory.threads.filter { $0.standing != .open && !$0.isWorking && $0.answers == nil && $0.call != .dismissed && ($0.standing != .possible || $0.call == .confirmed) }) }
  func ideas(about id: String?) -> [StoryEntry] { (id == nil ? memory.threads : element(id)?.entries ?? []).filter { $0.standing == .possible && $0.call == .none } }

  /// How an element and its ties have evolved. Answers stand with their questions, possibilities apart.
  func timeline(of e: StoryElement) -> [StoryEntry] {
    let shown = Set(memory.elements.filter { $0.call != .dismissed }.map(\.id))
    let ties = memory.links.filter { ($0.from == e.id || $0.to == e.id) && shown.contains($0.from) && shown.contains($0.to) && !$0.entry.isSame }.map(\.entry)
    let all = (e.history + ties).filter { $0.call != .dismissed && ($0.standing != .possible || $0.call == .confirmed) }, ids = Set(all.map(\.id))
    return ordered(all.enumerated().sorted { ($0.element.created, $0.offset) < ($1.element.created, $1.offset) }.map(\.element).filter { a in !(a.answers.map { ids.contains($0) && answer(to: $0)?.id == a.id } ?? false) })
  }
  func sameAs(_ e: StoryElement) -> [StoryLink] {
    memory.links.filter { l in l.entry.isSame && l.entry.call == .none && l.entry.onPage && answer(to: l.entry.id) == nil && (l.from == e.id || l.to == e.id) && element(l.from == e.id ? l.to : l.from)?.call != .dismissed }
  }
  /// The latest that is known between this element and each other one. What is certain comes before a guess.
  func relations(of e: StoryElement) -> [Tie] {
    let list = memory.links.filter { ($0.from == e.id || $0.to == e.id) && !$0.entry.isSame && $0.entry.call != .dismissed && ($0.entry.onPage || $0.entry.isOwned) && answer(to: $0.entry.id) == nil }
    let rank = Dictionary(ordered(list.map(\.entry)).enumerated().map { ($1.id, $0) }) { a, _ in a }
    var best: [String: StoryLink] = [:]
    for l in list.sorted(by: { (rank[$0.entry.id] ?? 0) < (rank[$1.entry.id] ?? 0) }) {
      let o = l.from == e.id ? l.to : l.from
      if let had = best[o], had.entry.holds, !l.entry.holds { continue }
      best[o] = l
    }
    return cast.compactMap { o in best[o.id].map { Tie(id: $0.id, other: o, text: $0.entry.text, isCertain: $0.entry.holds) } }
  }
  func chapterTitle(_ i: Int) -> String? {
    guard draft.chapters.indices.contains(i) else { return nil }
    return draft.chapters[i].title.isEmpty ? (draft.chapters.count > 1 ? "Chapter \(i + 1)" : nil) : draft.chapters[i].title
  }
}
