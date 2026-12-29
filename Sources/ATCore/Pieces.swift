import Foundation

extension String {
  public enum Piece { case words, sentences }
  /// Walks over words or sentences in any language, with the system's own rules. Set the last argument to stop.
  public func eachPiece(_ unit: Piece, _ body: (String, Range<String.Index>, inout Bool) -> Void) {
    #if os(Windows)
    // Foundation on Windows cannot do this; the ICU inside Windows can.
    var stop = false
    for r in Win.pieces(self, unit == .words ? .words : .sentences) { body(String(self[r]), r, &stop); if stop { return } }
    #else
    withoutActuallyEscaping(body) { body in
      enumerateSubstrings(in: startIndex..., options: unit == .words ? .byWords : .bySentences) { s, r, _, stop in
        guard let s else { return }
        var done = false
        body(s, r, &done)
        if done { stop = true }
      }
    }
    #endif
  }
}
