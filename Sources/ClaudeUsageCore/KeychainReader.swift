import Foundation

public struct KeychainCredentials: Equatable {
    public let accessToken: String
    public let refreshToken: String
}

public enum KeychainReader {
    public static let service = "Claude Code-credentials"
    public static let securityBinary = "/usr/bin/security"

    /// Reads the Claude Code OAuth blob via the `security` CLI. The system
    /// `/usr/bin/security` binary is on the keychain item's trusted-app list
    /// from the original Claude Code login, so this read is silent and never
    /// prompts the user for their login password.
    public static func read() throws -> KeychainCredentials {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: securityBinary)
        process.arguments = ["find-generic-password", "-s", service, "-w"]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError  = stderr

        do { try process.run() } catch {
            throw UsageError.keychainStatus(-1)
        }
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            if process.terminationStatus == 44 || process.terminationStatus == 51 {
                throw UsageError.notSignedIn
            }
            throw UsageError.keychainStatus(process.terminationStatus)
        }

        var data = stdout.fileHandleForReading.readDataToEndOfFile()
        while data.last == 0x0A || data.last == 0x0D { data.removeLast() }
        guard !data.isEmpty else { throw UsageError.notSignedIn }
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
