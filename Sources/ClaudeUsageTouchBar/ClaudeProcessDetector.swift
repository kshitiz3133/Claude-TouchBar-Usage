import Foundation

enum ClaudeProcessDetector {
    /// Returns true if at least one `claude` CLI process (other than this app)
    /// is currently running for the current user.
    static func isClaudeActive() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-axco", "command"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return false }

        let data = out.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else { return false }
        for line in text.split(separator: "\n") {
            let name = line.trimmingCharacters(in: .whitespaces)
            if name == "claude" { return true }
        }
        return false
    }
}
