import Testing
@testable import ClaudeUsageCore

@Suite struct ThresholdColorTests {
    @Test func greenBelowSixty() {
        #expect(ThresholdColor.semantic(for: 0)    == .green)
        #expect(ThresholdColor.semantic(for: 59.9) == .green)
    }
    @Test func yellowSixtyToEightyFive() {
        #expect(ThresholdColor.semantic(for: 60.0) == .yellow)
        #expect(ThresholdColor.semantic(for: 84.9) == .yellow)
    }
    @Test func redAtOrAboveEightyFive() {
        #expect(ThresholdColor.semantic(for: 85.0) == .red)
        #expect(ThresholdColor.semantic(for: 100)  == .red)
    }
}
