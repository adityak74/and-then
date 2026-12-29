import ATCore
import Foundation
import Testing
@testable import ATStore

/// A library is shared between a Mac and a PC, and sync compares files by their bytes. So both must write the same ones.
@Suite struct SameBytesTests {
  @Test func notesAndPiecesAreWrittenTheSameEverywhere() throws {
    let at = Date(timeIntervalSinceReferenceDate: 820_000_000.125)
    var p = Project(id: "a", title: "Mara / “the” kettle\té\u{1F431}", kind: .screenplay, created: at, modified: at)
    p.cast = [CastEntry(name: "Mara", look: "")]
    #expect(String(decoding: try Files.json(p), as: UTF8.self) == piece)
    #expect(String(decoding: try Files.json([Panel]()), as: UTF8.self) == "[\n\n]")
    var n = Note(id: "n", author: "you", kind: .note, quote: "a \"b\" \\ </c>", text: "x\ny", created: at)
    n.to = "Scout"
    #expect(String(decoding: try Files.json([n]), as: UTF8.self) == note)
  }
  private let piece = #"""
    {
      "cast" : [
        {
          "look" : "",
          "name" : "Mara"
        }
      ],
      "created" : 820000000.125,
      "finished" : false,
      "id" : "a",
      "kind" : "screenplay",
      "modified" : 820000000.125,
      "style" : "midnightInk",
      "title" : "Mara / “the” kettle\té🐱"
    }
    """#
  private let note = #"""
    [
      {
        "author" : "you",
        "created" : 820000000.125,
        "id" : "n",
        "kind" : "note",
        "quote" : "a \"b\" \\ </c>",
        "status" : "open",
        "text" : "x\ny",
        "to" : "Scout"
      }
    ]
    """#
}
