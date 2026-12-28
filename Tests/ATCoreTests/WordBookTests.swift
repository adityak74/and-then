import Foundation
import Testing
@testable import ATCore

@Suite struct WordBookTests {
  let book = WordBook()
  @Test func findsAWord() throws {
    let e = try #require(book.look("kettle"))
    #expect(e.word == "kettle" && e.senses.contains { $0.part == "noun" && $0.meaning.contains("boil") })
  }
  @Test(arguments: [("knew", "know"), ("kettles", "kettle"), ("carried", "carry"), ("happiest", "happy"), ("wolves", "wolf"),
                    ("“Kind”", "kind"), ("planned", "planned"), ("mother’s", "mother")])
  func findsForms(asked: String, word: String) throws { #expect(try #require(book.look(asked)).senses.isEmpty == false && book.look(asked)?.word == word) }
  @Test func aFormThatIsAlsoAWordShowsBoth() throws {
    let parts = Set(try #require(book.look("saw")).senses.map(\.part))
    #expect(parts.contains("noun") && parts.contains("verb"))
    #expect(try #require(book.look("saw")).senses.contains { $0.meaning.contains("perceive") })
  }
  @Test(arguments: [("stopped", "stop"), ("making", "make"), ("planned", "plan")]) func aWordMadeFromAVerbShowsTheVerb(asked: String, verb: String) throws {
    let s = try #require(book.look(asked)).senses
    #expect(s.contains { $0.word == asked } && s.contains { $0.word == verb && $0.part == "verb" })
    #expect(!s.contains { $0.word == verb && $0.part == "noun" })
  }
  @Test(arguments: ["news", "less", "bus", "nothing", "bed", "ring"]) func looksLikeAFormButIsNot(w: String) throws {
    #expect(Set(try #require(book.look(w)).senses.map { $0.word.lowercased() }) == [w])
  }
  @Test func givesSynonymsAndOpposites() throws {
    let s = try #require(book.look("happy")).senses
    #expect(s.contains { $0.opposites.contains("unhappy") } && s.contains { !$0.synonyms.isEmpty })
    #expect(!s.contains { $0.synonyms.contains("happy") })
  }
  @Test(arguments: ["", "   ", "zzxqv", "' or 1=1 --", String(repeating: "a", count: 5000), "雨"]) func unknownIsNil(w: String) { #expect(book.look(w) == nil) }
  @Test func completes() { let w = book.words(startingWith: "ket"); #expect(w.contains("kettle") && w.count <= 12) }
  @Test func missingFileIsQuiet() { let b = WordBook(file: URL(fileURLWithPath: "/nope")); #expect(!b.isAvailable && b.look("kettle") == nil) }
  @Test func isFast() { let t = Date(); for w in ["run", "set", "light", "knew", "break"] { _ = book.look(w) }; let s = Date().timeIntervalSince(t); print("SPEED five words \(s) s"); #expect(s < (tightSpeed ? 0.5 : 10)) }
}
