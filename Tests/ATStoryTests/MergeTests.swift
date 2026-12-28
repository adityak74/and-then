import ATCore
import Foundation
import Testing
@testable import ATStory

private func change(_ json: String) -> StoryChange { try! JSONDecoder().decode(StoryChange.self, from: Data(json.utf8)) }
private let page = "A woman sat on the old bench. “You’re late,\n  Aditya,” she said. He froze.\n\nA waiter wiped the table. “I am Mira Sen,” the woman said. “I knew your sister Leela.”"
private func draft(_ s: String = page) -> StoryDraft { StoryDraft(s, kind: .story) }
private let woman = #"{"elements":[{"ref":"n1","kind":"person","name":"Unknown woman","aliases":["the woman","she"],"line":"A woman on a bench","quote":"A woman sat on the old bench."}],"notes":[{"about":"n1","standing":"established","text":"She knows Aditya's name.","quote":"You're late, Aditya"},{"about":"n1","standing":"inferred","text":"She may have been waiting for him.","quote":"You're late, Aditya"},{"about":"n1","standing":"open","text":"How does she know his name?","quote":""}]}"#

@Suite struct MergeTests {
  func start(_ d: StoryDraft = draft()) -> StoryMemory { StoryMerge.apply(change(woman), to: StoryMemory(), draft: d).memory }
  func refs(_ m: StoryMemory) -> [String: String] { StoryDigest(m, passage: page, chapter: 0).ids }

  @Test func quotesAreFoundOnlyWordForWord() {
    let d = draft()
    #expect(d.find("\"You're late, Aditya,\" she said")?.words == "You’re late,\n  Aditya,” she said")
    #expect(d.find("you're late") == nil && d.find("You're late Aditya") == nil && d.find("oman sat") == nil && d.find("He froze!") == nil)
    #expect(d.evidence("He") == nil && d.find("") == nil && d.find("”") == nil)
    #expect(StoryDraft("Cafe\u{301} noir ferme tard", kind: .story).find("Café noir ferme")?.range.length == 16)
    #expect(StoryDraft("她站在旧车站里。没有人认识她。", kind: .story).evidence("没有人认识她") != nil)
    // Of several places, the nearest
    let twice = StoryDraft("He ran away. Then nothing. He ran away.", kind: .story)
    #expect(twice.find("He ran away", near: NSRange(location: 30, length: 2))?.range.location == 27)
  }

  @Test func readsAndLabels() throws {
    let m = start(), e = try #require(m.elements.first)
    #expect(e.name == "Unknown woman" && e.aliases == ["the woman"] && e.entries.map(\.standing) == [.established, .inferred, .open])
    #expect(e.entries[0].quote == "You’re late,\n  Aditya" && e.call == .none)
    let now = Date(timeIntervalSinceReferenceDate: 9)
    #expect(StoryMerge.apply(change(woman), to: StoryMemory(), draft: draft(), now: now).memory == StoryMerge.apply(change(woman), to: StoryMemory(), draft: draft(), now: now).memory)
  }

  @Test func unverifiedIsNeverEstablished() {
    let m = StoryMerge.apply(change(#"{"notes":[{"about":"e1","standing":"established","text":"She killed Leela.","quote":"She killed her"}],"links":[{"from":"e1","to":"e1","standing":"established","text":"x","quote":"y"}],"events":[{"text":"The station burns.","when":"","who":["e1"],"quote":"It burned"}],"clashes":[{"text":"no","first":"He froze.","second":"He melted."}]}"#), refs: refs(start()), to: start(), draft: draft()).memory
    let e = m.elements[0].entries.first { $0.text.contains("killed") }
    #expect(e?.standing == .inferred && e?.quote == "" && m.links.isEmpty && m.events.isEmpty && m.clashes.isEmpty)
  }

  @Test func aNameKeepsIdentityAndHistory() throws {
    let m = start(), d = draft()
    let r = StoryMerge.apply(change(#"{"elements":[{"ref":"e1","kind":"person","name":"Mira Sen","aliases":["Mira"],"line":"Says she knew Leela","quote":"I am Mira Sen"}],"answers":[{"ref":"q1","text":"She knew his sister.","quote":"I knew your sister Leela"},{"ref":"g1","text":"She was waiting.","quote":"not there at all"}]}"#), refs: refs(m), to: m, draft: d)
    let e = try #require(r.memory.elements.first)
    #expect(r.memory.elements.count == 1 && e.id == m.elements[0].id && e.name == "Mira Sen" && e.aliases.contains("Unknown woman"))
    #expect(Array(e.entries.prefix(3)) == m.elements[0].entries)
    #expect(e.entries.last?.answers == e.entries[2].id && e.entries.last?.standing == .established && e.entries.count == 4)
    #expect(r.news.map(\.kind) == [.answered])
    // A real name is not replaced by another
    let again = StoryMerge.apply(change(#"{"elements":[{"ref":"e1","kind":"person","name":"Leela","aliases":[],"line":"","quote":"I knew your sister Leela"}]}"#), refs: refs(r.memory), to: r.memory, draft: d).memory
    #expect(again.elements[0].name == "Mira Sen")
  }

  @Test func theWritersWordStands() {
    var m = start()
    m.elements[0].name = "The Stranger"; m.elements[0].nameIsWriters = true
    m.elements[0].entries[1].call = .confirmed
    m.elements[0].entries.append(StoryEntry(id: "line-x", standing: .inferred, text: "My own line", call: .confirmed, author: "you"))
    let hostile = #"{"elements":[{"ref":"e1","kind":"place","name":"Mira Sen","aliases":[],"line":"Hacked","quote":"I am Mira Sen"},{"ref":"n9","kind":"person","name":"The Stranger","aliases":[],"line":"","quote":"He froze."}]}"#
    let out = StoryMerge.apply(change(hostile), refs: refs(m), to: m, draft: draft(), author: "you").memory
    #expect(out.elements.count == 1 && out.elements[0].name == "The Stranger" && out.elements[0].kind == .person && out.elements[0].shownLine == "My own line")
    for e in m.elements[0].entries { #expect(out.elements[0].entries.contains(e)) }
    #expect(!out.allEntries.contains { $0.isWriters && $0.id != "line-x" })
  }

  @Test func dismissedStaysDismissed() {
    var m = start()
    m.elements[0].entries[1].call = .dismissed; m.elements[0].entries[2].call = .dismissed
    let again = StoryMerge.apply(change(#"{"notes":[{"about":"e1","standing":"inferred","text":"She seems to have waited for him.","quote":"You're late, Aditya"},{"about":"e1","standing":"open","text":"How did she know his name?","quote":""}],"questions":[{"text":"How does she know his name?","quote":""}]}"#), refs: refs(m), to: m, draft: draft()).memory
    #expect(again == m)
    m.elements[0].call = .dismissed
    for name in ["Unknown woman", "The unknown woman", "Woman"] {
      let e = "{\"elements\":[{\"ref\":\"n1\",\"kind\":\"person\",\"name\":\"\(name)\",\"aliases\":[],\"line\":\"x y\",\"quote\":\"A woman sat on the old bench.\"}],\"notes\":[{\"about\":\"n1\",\"standing\":\"established\",\"text\":\"She waits.\",\"quote\":\"A woman sat on the old bench.\"}]}"
      #expect(StoryMerge.apply(change(e), to: m, draft: draft()).memory == m)
    }
    #expect(!StoryDigest(m, passage: page, chapter: 0).ids.values.contains(m.elements[0].id))
  }

  @Test func quotesLeaveAndReturn() {
    let m = start(), gone = StoryMerge.recheck(m, draft: draft("Nothing here now."))
    #expect(gone.elements[0].entries.map(\.onPage) == [false, false, true] && gone.elements.count == 1)
    #expect(StoryMerge.recheck(gone, draft: draft()) == m)
    // Said again in other words: the entry moves, it is not doubled
    let other = draft("“You are late, Aditya,” said the woman.")
    let moved = StoryMerge.apply(change(#"{"notes":[{"about":"e1","standing":"established","text":"She knows Aditya's name.","quote":"You are late, Aditya"}]}"#), refs: refs(m), to: StoryMerge.recheck(m, draft: other), draft: other).memory
    #expect(moved.elements[0].entries.count == 3 && moved.elements[0].entries[0].onPage)
  }

  @Test func possibilitiesOnlyWhenAsked() {
    let m = start()
    #expect(StoryMerge.apply(change(#"{"notes":[{"about":"e1","standing":"possible","text":"She is a ghost.","quote":""}],"ideas":[{"text":"She is a ghost.","quote":""}]}"#), refs: refs(m), to: m, draft: draft()).memory == m)
    let i = StoryMerge.imagine(change(#"{"ideas":[{"text":"She is a ghost.","quote":""}]}"#), about: m.elements[0].id, to: m, draft: draft(), author: "claude", now: Date())
    #expect(i.elements[0].entries.last?.standing == .possible && !i.elements[0].entries.last!.isCanon)
  }

  @Test func damageDoesNoHarm() {
    let m = start()
    for bad in [#"{"elements":"no","notes":[1,{"about":7},{"about":"e9","standing":"established","text":"x y","quote":""}],"links":null}"#, "{}", #"{"answers":[{"ref":"e1","text":"x","quote":"He froze."}],"events":[{}]}"#] {
      #expect(StoryMerge.apply(change(bad), refs: refs(m), to: m, draft: draft()).memory == m)
    }
    let flood = "{\"elements\":[" + (0..<500).map { "{\"ref\":\"n\($0)\",\"kind\":\"person\",\"name\":\"P\($0)\",\"aliases\":[],\"line\":\"x y\",\"quote\":\"He froze.\"}" }.joined(separator: ",") + "]}"
    #expect(StoryMerge.apply(change(flood), to: m, draft: draft()).memory.elements.count <= 13)
    #expect(StoryMerge.clean("a\u{202E}b\u{0}\n c", 20) == "ab c" && StoryMerge.clean(String(repeating: "x", count: 300), 280) == nil && StoryMerge.agentName(" You ") == "agent")
  }

  @Test func readMarksFollowParagraphs() {
    let d = draft("One two three.\n\nFour five six."), first = d.unread([:])
    #expect(first.count == 1 && first[0].marks.count == 2)
    let read = Dictionary(uniqueKeysWithValues: first[0].marks.map { ($0, "0") })
    #expect(d.unread(read).isEmpty)
    #expect(draft("New at the top.\n\nOne two three.\n\nFour five, six!").unread(read).map(\.text) == ["New at the top."])
  }

  @Test func aLongNovelIsQuick() {
    let words = (0..<120_000).map { "word\($0 % 977)" }.joined(separator: " ").replacingOccurrences(of: "word0 ", with: "\n\n")
    var m = StoryMemory()
    m.threads = (0..<500).map { StoryEntry(id: "\($0)", standing: .established, text: "t\($0)", quote: "word\($0 + 1) word\($0 + 2) nowhere") }
    let from = Date(); m = StoryMerge.recheck(m, draft: draft(words))
    let took = Date().timeIntervalSince(from); print("SPEED recheck of 120,000 words, 500 quotes: \(took) s")
    #expect(!m.threads[0].onPage && took < (ProcessInfo.processInfo.environment["ANDTHEN_SPEED"] == "1" ? 6 : 60))
  }
}

/// Expectations on real answers, replayed.
@Suite struct ScoreTests {
  func replay(_ d: TestDraft, _ a: [String]) async throws -> StoryMemory { let s = Said(a); return try await Replay.run(d, advise: true) { _, _, _, _ in s.next() }.memory }

  @Test func station() async throws {
    let m = try await replay(Drafts.station, Answers.station), d = StoryDraft(Drafts.station.parts.joined(separator: "\n\n"), kind: .story)
    #expect(Set(m.elements.filter { $0.kind == .person }.map(\.name)) == ["Aditya", "Leela", "Mira Sen", "Aditya's mother"])
    let mira = try #require(m.elements.first { $0.name == "Mira Sen" }), aditya = try #require(m.elements.first { $0.name == "Aditya" })
    #expect(mira.aliases.contains("Unknown woman") && mira.aliases.contains("the woman") && aditya.aliases.contains("Adi"))
    #expect(!m.elements.contains { $0.name.lowercased().contains("boy") })
    #expect(m.clashes.count == 2)
    #expect(m.allEntries.contains { $0.answers != nil && $0.standing == .established })
    #expect(m.links.contains { Set([$0.from, $0.to]) == Set([mira.id, m.elements.first { $0.name == "Leela" }!.id]) && $0.entry.standing == .established })
    for e in m.allEntries where e.standing == .established { #expect(d.evidence(e.quote) != nil) }
  }
  @Test func others() async throws {
    let a = try await replay(Drafts.article, Answers.article)
    #expect(Set(a.elements.filter { $0.kind == .person }.map(\.name)) == ["Ilse Brandt", "Jonas Falk"] && a.elements.contains { $0.kind == .idea })
    let s = try await replay(Drafts.screenplay, Answers.screenplay)
    #expect(s.elements.filter { $0.kind == .person }.count == 3 && !s.elements.contains { $0.name.lowercased().contains("docker") })
    let h = try await replay(Drafts.hindi, Answers.hindi)
    #expect(h.elements.contains { $0.name == "ज़ुबैदा" && !$0.aliases.isEmpty } && h.elements.filter { $0.kind == .person }.count == 3)
    #expect(h.allEntries.allSatisfy { !$0.text.contains { $0.isASCII && $0.isLetter } })
  }
}
