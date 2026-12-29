import Foundation
import Testing
@testable import ATWindows

@Suite struct DoorTests {
  @Test func unknownCallsAnswerPlainly() { #expect(Core.shared.now("nonsense", [:]).contains("error")) }
}
