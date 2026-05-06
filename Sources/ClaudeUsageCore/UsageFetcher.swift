import Foundation

public final class UsageFetcher {
    public static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    public static let betaHeader = "oauth-2025-04-20"

    private let session: URLSession
    private let tokenProvider: () throws -> String
    private let tokenRefresher: () async throws -> String

    public init(session: URLSession,
                tokenProvider: @escaping () throws -> String,
                tokenRefresher: @escaping () async throws -> String) {
        self.session = session
        self.tokenProvider = tokenProvider
        self.tokenRefresher = tokenRefresher
    }

    public func fetch() async throws -> Usage {
        let firstToken = try tokenProvider()
        let (data, status) = try await get(token: firstToken)
        if status == 401 {
            let refreshed: String
            do { refreshed = try await tokenRefresher() }
            catch { throw UsageError.notSignedIn }
            let (data2, status2) = try await get(token: refreshed)
            return try decodeOrThrow(data: data2, status: status2)
        }
        return try decodeOrThrow(data: data, status: status)
    }

    private func get(token: String) async throws -> (Data, Int) {
        var req = URLRequest(url: Self.endpoint)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(Self.betaHeader, forHTTPHeaderField: "anthropic-beta")
        do {
            let (data, response) = try await session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            return (data, status)
        } catch {
            throw UsageError.network(error.localizedDescription)
        }
    }

    private func decodeOrThrow(data: Data, status: Int) throws -> Usage {
        switch status {
        case 200..<300:
            do { return try Usage.decoder.decode(Usage.self, from: data) }
            catch { throw UsageError.decodingFailed(String(describing: error)) }
        case 401:
            throw UsageError.notSignedIn
        default:
            throw UsageError.http(status)
        }
    }
}
