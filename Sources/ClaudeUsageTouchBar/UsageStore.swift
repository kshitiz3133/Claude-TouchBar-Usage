import Foundation
import ClaudeUsageCore

public extension Notification.Name {
    static let usageDidUpdate = Notification.Name("ClaudeUsageDidUpdate")
}

final class UsageStore {
    static let shared = UsageStore()
    private(set) var lastGood: Usage?
    private(set) var lastError: UsageError?
    private(set) var lastFetched: Date?
    private(set) var idle: Bool = true

    func update(success: Usage) {
        lastGood = success
        lastError = nil
        lastFetched = Date()
        idle = false
        post()
    }
    func update(failure: UsageError) {
        lastError = failure
        lastFetched = Date()
        idle = false
        post()
    }
    func markIdle() {
        if !idle {
            idle = true
            post()
        }
    }
    private func post() {
        NotificationCenter.default.post(name: .usageDidUpdate, object: self)
    }
}
