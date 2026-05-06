import Foundation

enum Log {
    private static let url: URL = {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ClaudeUsageTouchBar.log")
    }()

    private static let queue = DispatchQueue(label: "log.write")
    private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()

    static func info(_ msg: String)  { write("INFO",  msg) }
    static func warn(_ msg: String)  { write("WARN",  msg) }
    static func error(_ msg: String) { write("ERROR", msg) }

    private static func write(_ level: String, _ msg: String) {
        let line = "\(formatter.string(from: Date())) [\(level)] \(msg)\n"
        queue.async {
            if let data = line.data(using: .utf8) {
                if FileManager.default.fileExists(atPath: url.path) {
                    if let h = try? FileHandle(forWritingTo: url) {
                        _ = try? h.seekToEnd()
                        try? h.write(contentsOf: data)
                        try? h.close()
                    }
                } else {
                    try? data.write(to: url)
                }
            }
        }
    }
}
