import AppKit

final class PollScheduler {
    private let interval: TimeInterval
    private var timer: Timer?
    private let action: () -> Void

    init(interval: TimeInterval = 60, action: @escaping () -> Void) {
        self.interval = interval
        self.action = action
    }

    func start() {
        fire()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.fire()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(didWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    @objc private func didWake() { fire() }
    private func fire() { action() }

    deinit {
        timer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}
