import Testing
import Foundation
@testable import ClaudeUsageCore

@Suite struct KeychainParserTests {
    @Test func parsesValidBlob() throws {
        let blob = #"""
        {"claudeAiOauth":{"accessToken":"sk-ant-oat01-AAA","refreshToken":"sk-ant-ort01-BBB","expiresAt":1746000000000}}
        """#.data(using: .utf8)!

        let creds = try KeychainReader.parse(blob)

        #expect(creds.accessToken == "sk-ant-oat01-AAA")
        #expect(creds.refreshToken == "sk-ant-ort01-BBB")
    }

    @Test func rejectsMalformedBlob() {
        let blob = Data("not json".utf8)
        #expect(throws: (any Error).self) {
            try KeychainReader.parse(blob)
        }
    }

    @Test func rejectsMissingClaudeAiOauthKey() {
        let blob = Data(#"{"otherKey":{}}"#.utf8)
        #expect(throws: (any Error).self) {
            try KeychainReader.parse(blob)
        }
    }
}
