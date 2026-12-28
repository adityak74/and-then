import Foundation
import Testing
@testable import AndThen

@Suite struct ImportTests {
  static let words = "“Café” — naïve, she said.\n\nIt cost £5.\n"
  @Test func unicode() {
    let w = Self.words, bom = Data([0xEF, 0xBB, 0xBF])
    #expect(Import.text(Data(w.utf8)) == w)
    #expect(Import.text(bom + Data(w.utf8)) == w)
    for e in [String.Encoding.utf16, .utf16LittleEndian, .utf16BigEndian, .utf32] { #expect(Import.text(w.data(using: e)!) == w, "\(e)") }
    #expect(Import.text(Data([0xFF, 0xFE]) + "雨が降る。".data(using: .utf16LittleEndian)!) == "雨が降る。")
    #expect(Import.text(Data()) == "" && Import.text(bom) == "")
  }
  @Test func lineEnds() {
    #expect(Import.text(Data("a\r\n\r\nb\rc\nd".utf8)) == "a\n\nb\nc\nd")
    #expect(Import.text("a\r\nb".data(using: .utf16)!) == "a\nb")
  }
  @Test(arguments: ["“Café” — naïve, she said. It cost £5.", "Él dijo: «mañana», y se fue.", "Der Bäcker saß draußen und aß Käse.", "é", "ÉTÉ", "Don’t.", "5 £ — “¿Qué?”"])
  func windows1252(_ t: String) { #expect(Import.text(t.data(using: .windowsCP1252)!) == t) }
  @Test func otherOldEncodings() {
    let ja = "雨が降っていた。彼女は台所の窓を開けた。", ru = "Чайник стоял на плите уже час, когда Марина заметила вторую чашку."
    let pl = "Szła powoli przez całą wieś, a żółty pies biegł za nią."
    #expect(Import.text(pl.data(using: .windowsCP1250)!) == pl)
    #expect(Import.text(ja.data(using: .shiftJIS)!) == ja)
    #expect(Import.text(ru.data(using: .windowsCP1251)!) == ru)
  }
  @Test func notText() {
    #expect(Import.text(Data([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 13, 0xFF, 0, 0xD8, 1, 2, 3, 0, 9])) == nil)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString).txt")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
    #expect(throws: (any Error).self) { try Import.read(dir) }
  }
}
