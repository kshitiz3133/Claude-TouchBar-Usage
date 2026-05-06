import Testing
import Foundation
@testable import ClaudeUsageCore

@Suite(.serialized) struct UsageFetcherTests {
    static let sampleJSON: Data = #"""
    {
      "five_hour":  { "utilization": 7.0,  "resets_at": "2026-05-06T16:00:00.256071+00:00" },
      "seven_day":  { "utilization": 29.0, "resets_at": "2026-05-10T02:00:01.256099+00:00" }
    }
    """#.data(using: .utf8)!

    private func makeSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    @Test func twoHundredDecodes() async throws {
        StubURLProtocol.responses = [.success(body: Self.sampleJSON, status: 200)]
        let fetcher = UsageFetcher(session: makeSession(),
                                   tokenProvider: { "tok-A" },
                                   tokenRefresher: { throw UsageError.notSignedIn })
        let usage = try await fetcher.fetch()
        #expect(abs(usage.fiveHour.utilization - 7.0) < 0.001)
    }

    @Test func fourOhOneTriggersRefreshAndRetries() async throws {
        StubURLProtocol.responses = [
            .success(body: Data(), status: 401),
            .success(body: Self.sampleJSON, status: 200),
        ]
        let counter = RefreshCounter()
        let fetcher = UsageFetcher(session: makeSession(),
                                   tokenProvider: { "tok-A" },
                                   tokenRefresher: { await counter.bump(); return "tok-B" })
        let usage = try await fetcher.fetch()
        #expect(await counter.value == 1)
        #expect(abs(usage.sevenDay.utilization - 29.0) < 0.001)
    }

    @Test func fourOhOneTwiceMapsToNotSignedIn() async {
        StubURLProtocol.responses = [
            .success(body: Data(), status: 401),
            .success(body: Data(), status: 401),
        ]
        let fetcher = UsageFetcher(session: makeSession(),
                                   tokenProvider: { "tok-A" },
                                   tokenRefresher: { "tok-B" })
        await #expect(throws: UsageError.notSignedIn) {
            _ = try await fetcher.fetch()
        }
    }
}

actor RefreshCounter {
    var value = 0
    func bump() { value += 1 }
}

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    enum Response { case success(body: Data, status: Int) }
    nonisolated(unsafe) static var responses: [Response] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard !Self.responses.isEmpty else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let next = Self.responses.removeFirst()
        switch next {
        case .success(let body, let status):
            let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}
