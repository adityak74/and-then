import Foundation
import Testing
@testable import ATCore

private func para(_ n: Int, _ word: String = "word") -> String { (0..<n).map { "\(word)\($0)" }.joined(separator: " ") + "." }
@discardableResult
private func checked(_ text: String, _ kind: WorkKind = .story) -> (chapters: [Chapter], beats: [Beat]) {
  let r = Beats.split(text, kind: kind), ns = text as NSString
  for b in r.beats {
    #expect(ns.substring(with: b.range) == b.text)
    let c = r.chapters[b.chapter].range
    #expect(b.range.location >= c.location && NSMaxRange(b.range) <= NSMaxRange(c))
  }
  #expect(r.chapters.first?.range.location == 0)
  #expect(NSMaxRange(r.chapters.last!.range) == ns.length)
  for (a, b) in zip(r.chapters, r.chapters.dropFirst()) { #expect(NSMaxRange(a.range) == b.range.location) }
  return r
}
private func panel(_ text: String, _ id: String, _ t: Double = 0) -> Panel {
  Panel(id: id, beatText: text, style: .gouache, quote: "", alt: "", mood: "#000000", created: Date(timeIntervalSince1970: t))
}
private func beat(_ text: String, _ id: Int = 0) -> Beat { Beat(id: id, chapter: 0, range: NSRange(), text: text) }

struct Sample: Sendable, CustomTestStringConvertible {
  var name: String, a: String, b: String, edited: String, words: ClosedRange<Int>, sceneBreak: String
  var testDescription: String { name }
  static let all = [
    Sample(name: "Japanese", a: "彼女は台所の窓を開けて、冷たい朝の空気を吸い込んだ。やかんはまだ歌わない。", b: "駅前の本屋は雨の日だけ開いていて、店主は猫と将棋を指していた。",
           edited: "彼女は台所の窓を静かに開けて、冷たい朝の空気を吸い込んだ。やかんはまだ歌わない。", words: 15...26, sceneBreak: "◇"),
    Sample(name: "Thai", a: "เธอเปิดหน้าต่างห้องครัวและสูดอากาศเย็นยามเช้า กาต้มน้ำยังไม่ร้องเพลง", b: "ร้านหนังสือหน้าสถานีเปิดเฉพาะวันที่ฝนตก เจ้าของร้านเล่นหมากรุกกับแมว",
           edited: "เธอเปิดหน้าต่างห้องครัวช้าๆและสูดอากาศเย็นยามเช้า กาต้มน้ำยังไม่ร้องเพลง", words: 10...22, sceneBreak: "* * *"),
    Sample(name: "Arabic", a: "فتحت نافذة المطبخ وتنفست هواء الصباح البارد، ولم يغنِّ الإبريق بعد؟", b: "كانت المكتبة قرب المحطة تفتح أبوابها في الأيام الممطرة فقط.",
           edited: "فتحت نافذة المطبخ ببطء وتنفست هواء الصباح البارد، ولم يغنِّ الإبريق بعد؟", words: 11...11, sceneBreak: "＊＊＊"),
    Sample(name: "Hindi", a: "उसने रसोई की खिड़की खोली और सुबह की ठंडी हवा में साँस ली ।", b: "स्टेशन के पास किताबों की दुकान केवल बारिश के दिन खुलती थी।",
           edited: "उसने रसोई की खिड़की धीरे से खोली और सुबह की ठंडी हवा में साँस ली ।", words: 13...13, sceneBreak: "---"),
    Sample(name: "Hebrew", a: "היא פתחה את חלון המטבח ונשמה את אוויר הבוקר הקר.", b: "חנות הספרים ליד התחנה נפתחה רק בימים גשומים.",
           edited: "היא פתחה לאט את חלון המטבח ונשמה את אוויר הבוקר הקר.", words: 10...10, sceneBreak: "***"),
    Sample(name: "Chinese", a: "她打开厨房的窗户，吸了一口清晨的冷空气。水壶还没有唱歌。", b: "车站前的书店只在下雨天开门，老板和猫下着象棋。",
           edited: "她慢慢打开厨房的窗户，吸了一口清晨的冷空气。水壶还没有唱歌。", words: 12...22, sceneBreak: "———"),
  ]
}

@Suite struct BeatsTests {
  @Test func emptyAndPlain() {
    #expect(checked("").beats.isEmpty)
    #expect(checked("\n\n  \n\u{3000}\n").beats.isEmpty)
    let r = checked("Just a line")
    #expect(r.chapters.map(\.title) == [""])
    #expect(r.beats.map(\.text) == ["Just a line"])
  }

  @Test func headingsMakeChaptersNotBeats() {
    let r = checked("# One\n\nFirst.\n\n### Small\n\nSecond.\n\n## Two ##\n\n# Three\nThird.\n#hashtag stays")
    #expect(r.chapters.map(\.title) == ["One", "Two", "Three"])
    #expect(r.beats.map(\.text) == ["First.", "Second.", "Third.\n#hashtag stays"])
    #expect(r.beats.map(\.chapter) == [0, 0, 2])
  }

  @Test func textBeforeTheFirstHeading() {
    let r = checked("Prologue.\n\n# One\nBody.")
    #expect(r.chapters.map(\.title) == ["", "One"])
    #expect(r.beats.map(\.chapter) == [0, 1])
  }

  @Test(arguments: ["***", "---", "* * *", "  ***  ", "＊　＊　＊", "◇◆◇", "※", "⁂"]) func sceneBreaks(mark: String) {
    #expect(checked("One.\n\n\(mark)\n\nTwo.").beats.map(\.text) == ["One.", "Two."])
  }
  @Test(arguments: ["……", "*", "- item", "--", "・・・"]) func notSceneBreaks(mark: String) {
    #expect(checked("One.\n\n\(mark)\n\nTwo.").beats.count == 1)
  }

  @Test func groupsToAbout120Words() {
    #expect(checked((0..<12).map { _ in para(39) }.joined(separator: "\n\n")).beats.count == 3)
    #expect(checked((0..<12).map { _ in para(40) }.joined(separator: "\n")).beats.count == 4)
    #expect(checked(para(80) + "\n\n" + para(300)).beats.count == 2)
    // Hard-wrapped lines are not cut mid-sentence.
    let wrapped = (0..<30).map { "these are ten words on a wrapped line number \($0)" }.joined(separator: "\n")
    #expect(checked(wrapped + ".\nNext.").beats.map(\.text) == [wrapped + ".", "Next."])
  }

  @Test func emojiAndCRLF() {
    let r = checked("# Café 👩‍👩‍👧\r\n\r\nShe waved 👋🏽 and left.\r\n\r\n***\r\n\r\n日本語の文。\r\nMore é\u{301} 🎬\r\n")
    #expect(r.chapters.map(\.title) == ["Café 👩‍👩‍👧"])
    #expect(r.beats.map(\.text) == ["She waved 👋🏽 and left.", "日本語の文。\r\nMore é\u{301} 🎬"])
  }

  @Test func screenplay() {
    let r = checked("INT. KITCHEN - NIGHT\n\nThe kettle waits.\n\nMARA\nInt he morning.\n\n.THE ROOF\n\nWind.\n\n...and then\n\next. yard\n\nINT./EXT. CAR\n\nRain.\n\n○台所・夜\n\nやかん。", .screenplay)
    #expect(r.chapters.map(\.title) == [""])
    #expect(r.beats.map { $0.text.components(separatedBy: "\n")[0] } == ["INT. KITCHEN - NIGHT", ".THE ROOF", "INT./EXT. CAR", "○台所・夜"])
    #expect(checked("# Act one\n\nINT. A\n\nx\n\n# Act two\n\nINT. B\n\ny", .screenplay).beats.map(\.chapter) == [0, 1])
  }

  @Test func codeFencesAreNotStructure() {
    let r = checked("Run:\n\n```\n# not a chapter\n---\n```\n\nDone.")
    #expect(r.chapters.count == 1 && r.beats.count == 1)
    #expect(checked("```\n# Still a chapter while the fence is open\nx").chapters.count == 2)
  }

  @Test(arguments: Sample.all) func everyScript(s: Sample) {
    #expect(s.words.contains(Beats.words(s.a)), "\(Beats.words(s.a))")
    #expect(checked("# \(s.b)\n\n\(s.a)\n\n\(s.sceneBreak)\n\n\(s.b)\r\n").beats.map(\.text) == [s.a, s.b])
    // One paragraph per line, no blank lines: beats still end near 120 words.
    let long = checked(Array(repeating: s.a, count: 60).joined(separator: "\n"))
    #expect(long.beats.count >= 3)
    for b in long.beats.dropLast() { #expect((120...150).contains(Beats.words(b.text))) }
    // An edited beat keeps its panel; another passage does not take it.
    let m = Beats.match(beats: [beat(s.b, 0), beat(s.edited, 1)], panels: [panel(s.a, "a")])
    #expect(m[1]?.id == "a" && m[0] == nil)
    #expect(!Beats.isStale(panel(s.a, "a"), for: beat(s.edited)))
    #expect(Beats.isStale(panel(s.a, "a"), for: beat(s.b)))
  }

  @Test func words() {
    #expect(Beats.words("") == 0)
    #expect(Beats.words("It's — “fine”, *really*  3 times ❤️ 👋🏽\r\n***\n«Quoi\u{a0}?»") == 6)
    #expect(Beats.words("안녕하세요 세계") == 2)
    #expect(Beats.words("a\nb\n東京\n") == 3)
  }

  @Test func matching() {
    let a = "the kettle sang to Mara in the dark", b = "rain fell over seven quiet boats"
    // Identical wins over near, each panel once, newest on ties.
    let m = Beats.match(beats: [beat(a + " again", 0), beat(a, 1), beat(b, 2)], panels: [panel(a, "old", 1), panel(a, "new", 2), panel("nothing alike", "x", 9)])
    #expect(m[1]?.id == "new" && m[0]?.id == "old" && m[2] == nil)
    #expect(Beats.match(beats: [beat(a + " again")], panels: [panel(a, "new", 2), panel(a, "old", 1)])[0]?.id == "new")
  }

  @Test func stale() {
    let ten = "a b c d e f g h i j"
    #expect(!Beats.isStale(panel(ten, "p"), for: beat(ten + " k l")))
    #expect(!Beats.isStale(panel(ten, "p"), for: beat(ten + " k l m n o p q r s t u v w x y z")))      // only written on
    #expect(Beats.isStale(panel(ten, "p"), for: beat("a b c k l m n o p q r s t u v w x y z")))
    #expect(Beats.isStale(panel(ten, "p"), for: beat("a b c d e v w x y z")))
    #expect(!Beats.isStale(panel("", "p"), for: beat("")))
  }
}

/// The tight limits hold on a quiet Mac, with ANDTHEN_SPEED=1. Without it only a gross slowdown fails.
let tightSpeed = ProcessInfo.processInfo.environment["ANDTHEN_SPEED"] == "1"

@Suite(.serialized) struct BeatsSpeed {
  private func best(_ f: () -> Void) -> Duration { (0..<5).map { _ in ContinuousClock().measure(f) }.min()! }
  @Test func aBook() {
    var text = ""
    for i in 0..<1250 { text += (i % 50 == 0 ? "# Chapter \(i)\n\n" : "") + para(80, "héllo") + "\n\n" }
    #expect(Beats.words(text) >= 100_000)
    let t = best { _ = Beats.split(text, kind: .story) }
    print("SPEED english \(t)")
    #expect(t < .milliseconds(tightSpeed ? 50 : 2000))
  }
  @Test func aThaiBook() {
    let s = Sample.all[1]
    let text = (0..<3700).map { "\($0) \(s.a) \(s.b)" }.joined(separator: "\n")
    var words = 0
    let cold = ContinuousClock().measure { words = Beats.words(text) }
    var n = 0
    let warm = best { n += 1; _ = Beats.split(text + "\nใหม่ \(n)", kind: .story) }
    print("SPEED thai \(words) words, first \(cold), then \(warm)")
    #expect(words >= 100_000)
    #expect(warm < .milliseconds(tightSpeed ? 50 : 2000))
  }
}

@Suite struct MoodTests {
  @Test(arguments: [true, false]) func readableInEveryLight(dark: Bool) {
    var low = (ink: 21.0, faint: 21.0, accent: 21.0)
    let steps = stride(from: 0, through: 255, by: 17)
    var moods: [String?] = [nil, "", "nonsense", "#12345"]
    for r in steps { for g in steps { for b in steps { moods.append(String(format: "#%02X%02x%02X", r, g, b)) } } }
    for mood in moods {
      let c = MoodColors(mood: mood, dark: dark)
      low = (min(low.ink, MoodColors.contrast(c.ink, c.ground)), min(low.faint, MoodColors.contrast(c.faint, c.ground)), min(low.accent, MoodColors.contrast(c.accent, c.ground)))
    }
    #expect(low.ink >= 7 && low.faint >= 4.5 && low.accent >= 4.5, "\(low)")
  }
  @Test func moodTints() {
    let warm = MoodColors(mood: "#D08030", dark: false).ground, plain = MoodColors(mood: nil, dark: false).ground
    #expect(warm.r > warm.b + 0.03)
    #expect(plain.b >= plain.r && plain.b - plain.r < 0.02)
  }
}
