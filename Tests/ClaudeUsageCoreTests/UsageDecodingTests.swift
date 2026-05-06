import Testing
import Foundation
@testable import ClaudeUsageCore

@Suite struct UsageDecodingTests {
    @Test func decodesLiveSampleResponse() throws {
        let json = #"""
        {
          "five_hour":  { "utilization": 7.0,  "resets_at": "2026-05-06T16:00:00.256071+00:00" },
          "seven_day":  { "utilization": 29.0, "resets_at": "2026-05-10T02:00:01.256099+00:00" },
          "extra_usage": { "is_enabled": true, "monthly_limit": 100, "used_credits": 68.0, "utilization": 68.0, "currency": "USD" }
        }
        """#.data(using: .utf8)!

        let usage = try Usage.decoder.decode(Usage.self, from: json)

        #expect(abs(usage.fiveHour.utilization - 7.0) < 0.001)
        #expect(abs(usage.sevenDay.utilization - 29.0) < 0.001)
        #expect(usage.fiveHour.resetsAt != nil)
    }

    @Test func handlesNullSubFields() throws {
        let json = #"""
        {
          "five_hour":  { "utilization": 0.0, "resets_at": null },
          "seven_day":  { "utilization": 0.0, "resets_at": null }
        }
        """#.data(using: .utf8)!

        let usage = try Usage.decoder.decode(Usage.self, from: json)
        #expect(usage.fiveHour.resetsAt == nil)
        #expect(usage.sevenDay.resetsAt == nil)
    }
}
