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

    func update(success: Usage) {
        lastGood = success
        lastError = nil
        lastFetched = Date()
        post()
    }
    func update(failure: UsageError) {
        lastError = failure
        lastFetched = Date()
        post()
    }
    private func post() {
        NotificationCenter.default.post(name: .usageDidUpdate, object: self)
    }
}
