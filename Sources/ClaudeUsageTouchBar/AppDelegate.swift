import AppKit
import ClaudeUsageCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menu: MenuBarController?
    private var touchBar: TouchBarController?
    private var poller: PollScheduler?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.info("App launched")

        let fetcher = UsageFetcher(
            session: .shared,
            tokenProvider: { try KeychainReader.read().accessToken },
            tokenRefresher: {
                throw UsageError.notSignedIn
            }
        )

        menu = MenuBarController(onRefresh: { [weak self] in self?.poll(fetcher: fetcher) })
        touchBar = TouchBarController()
        touchBar?.install()

        poller = PollScheduler { [weak self] in self?.poll(fetcher: fetcher) }
        poller?.start()
    }

    private func poll(fetcher: UsageFetcher) {
        if !ClaudeProcessDetector.isClaudeActive() {
            UsageStore.shared.markIdle()
            return
        }
        Task { @MainActor in
            do {
                let usage = try await fetcher.fetch()
                UsageStore.shared.update(success: usage)
                Log.info("Updated: 5h=\(usage.fiveHour.utilization)% 7d=\(usage.sevenDay.utilization)%")
            } catch let e as UsageError {
                UsageStore.shared.update(failure: e)
                Log.warn("Fetch failed: \(e)")
            } catch {
                UsageStore.shared.update(failure: .network(error.localizedDescription))
                Log.error("Unknown fetch error: \(error)")
            }
        }
    }
}
