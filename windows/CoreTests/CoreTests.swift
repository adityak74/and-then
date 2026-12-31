import Foundation
import Testing
@testable import ATWindows

/// The door as the C# app uses it: a name and a JSON object in, a JSON object out.
@Suite(.serialized) struct DoorTests {
  static let home: URL = {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("at-door-\(UUID().uuidString)", isDirectory: true)
    #if os(Windows)
    _ = _putenv_s("ANDTHEN_HOME", u.path)
    #else
    setenv("ANDTHEN_HOME", u.path, 1)
    #endif
    return u
  }()
  init() { _ = Self.home }
  private func now(_ m: String, _ p: Object = [:]) throws -> Any {
    let o = try #require(JSONSerialization.jsonObject(with: Data(Core.shared.now(m, p).utf8)) as? Object)
    if let e = o["error"] as? String { throw Said(e) }
    return try #require(o["ok"])
  }
  struct Said: Error { let text: String; init(_ t: String) { text = t } }

  @Test func unknownCallsAnswerPlainly() { #expect(Core.shared.now("nonsense", [:]) == #"{"error":"There is no nonsense."}"#) }
  @Test func aPieceKeepsItsWordsByteForByte() throws {
    let p = try #require(now("create", ["title": "Kettle", "kind": "story", "text": ""]) as? Object), id = try #require(p["id"] as? String)
    let words = "# Café\n\nשלום 👩‍👩‍👧 \u{2028}“so”\\ \"it\" went\n"
    _ = try now("saveText", ["id": id, "text": words])
    #expect(try now("text", ["id": id]) as? String == words)
    let folder = Self.home.appendingPathComponent("Library/\(id)")
    #expect(try Data(contentsOf: folder.appendingPathComponent("draft.md")) == Data(words.utf8))
    _ = try now("trash", ["id": id])
    #expect(throws: Said.self) { try now("text", ["id": id]) }
    let entry = try #require((now("trashed") as? [Object])?.first?["entry"] as? String)
    _ = try now("putBack", ["entry": entry])
    #expect(try now("text", ["id": id]) as? String == words)
  }
  @Test func pagesNobodyWroteOnAreUsedAgainAndNotListed() async throws {
    func listed() async throws -> Set<String> {
      let all = try #require(try await Core.slow["pieces"]!(Core.shared, Params([:])) as? [Object])
      return Set(all.compactMap { ($0["project"] as? Object)?["id"] as? String })
    }
    func make(_ title: String, _ text: String = "") throws -> String { try #require((now("create", ["title": title, "kind": "article", "text": text]) as? Object)?["id"] as? String) }
    let empty = try make("Untitled Article"), named = try make("Harbour"), written = try make("Untitled Article", "Hello."), noted = try make("Untitled Article")
    let note = try now("newNote", ["author": "you", "kind": "note", "quote": "", "text": "Begin with the rain."])
    _ = try now("saveNotes", ["id": noted, "notes": [note]])
    let cleared = try make("Untitled Article"); _ = try now("saveText", ["id": cleared, "text": "Once."]); _ = try now("takeSnapshot", ["id": cleared, "reason": "Before"]); _ = try now("saveText", ["id": cleared, "text": ""])
    #expect(try (now("blank", ["kind": "article"]) as? Object)?["id"] as? String == empty)
    let l = try await listed()
    #expect(!l.contains(empty) && l.isSuperset(of: [named, written, noted, cleared]))
    #expect(try now("text", ["id": empty]) as? String == "")          // hidden, not deleted
    _ = try now("saveText", ["id": empty, "text": "Now it is something."])
    #expect(try (now("blank", ["kind": "article"]) as? Object)?["id"] == nil)
  }
  @Test func voiceNotesPassTheDoor() async throws {
    let id = try #require((now("create", ["title": "Untitled Script", "kind": "script", "text": ""]) as? Object)?["id"] as? String)
    #expect(try (now("voices", ["id": id]) as? [Object])?.isEmpty == true)
    _ = try now("saveVoices", ["id": id, "voices": [["id": "v1", "quote": "", "at": 0, "text": NSNull(), "tags": NSNull(), "seconds": 2.5, "status": "open", "created": 788_000_000.5] as Object]])
    let v = try #require((now("voices", ["id": id]) as? [Object])?.first)
    #expect(v["text"] == nil && v["seconds"] as? Double == 2.5 && v["status"] as? String == "open")
    #expect(try (now("blank", ["kind": "script"]) as? Object)?["id"] as? String != id)      // an idea said out loud is something
    #expect(try now("tidyTags", ["tags": " Plot, plot,#Fix Later ,"]) as? [String] == ["plot", "fix later"])
    #expect(try ((now("languages") as? Object)?["all"] as? [Object])?.count == 4)
    await #expect(throws: (any Error).self) { try await Core.slow["hear"]!(Core.shared, Params(["samples": "/nowhere.f32", "language": "en", "names": [String]()])) }
  }
  @Test func aFinishedPieceKeepsItsPageAndItsDate() throws {
    var p = try #require(now("create", ["title": "Ended", "kind": "story", "text": "Done."]) as? Object); let id = try #require(p["id"] as? String)
    p["finished"] = true; p["ended"] = 788_000_000.5; p["paper"] = "bluescreen"; _ = try now("save", ["project": p])
    let q = try #require((now("projects") as? [Object])?.first { $0["id"] as? String == id })
    #expect(q["finished"] as? Bool == true && q["paper"] as? String == "bluescreen" && abs((q["ended"] as? Double ?? 0) - 788_000_000.5) < 1)
  }
  @Test func placesAreCountedAsTheAppCountsThem() throws {
    let o = try #require(now("wordAt", ["text": "👩‍👩‍👧 the kettle", "at": 14]) as? Object)
    #expect(o["start"] as? Int == 13 && o["length"] as? Int == 6)
  }
  @Test func dictionaryAnswers() throws { #expect(((try now("word", ["word": "kettle"]) as? Object)?["senses"] as? [Object])?.isEmpty == false) }
}
