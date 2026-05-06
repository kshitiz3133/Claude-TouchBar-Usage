import Foundation
import Security

public struct KeychainCredentials: Equatable {
    public let accessToken: String
    public let refreshToken: String
}

public enum KeychainReader {
    public static let service = "Claude Code-credentials"

    public static func read() throws -> KeychainCredentials {
        let query: [String: Any] = [
            kSecClass as String:       kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String:  true,
            kSecMatchLimit as String:  kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            throw UsageError.notSignedIn
        }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> KeychainCredentials {
        struct Envelope: Decodable {
            struct OAuth: Decodable {
                let accessToken: String
                let refreshToken: String
            }
            let claudeAiOauth: OAuth
        }
        let env = try JSONDecoder().decode(Envelope.self, from: data)
        return KeychainCredentials(
            accessToken: env.claudeAiOauth.accessToken,
            refreshToken: env.claudeAiOauth.refreshToken
        )
    }
}
