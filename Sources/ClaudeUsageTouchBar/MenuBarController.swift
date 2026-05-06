import AppKit
import ServiceManagement

final class MenuBarController: NSObject {
    private let statusItem: NSStatusItem
    private let onRefresh: () -> Void

    init(onRefresh: @escaping () -> Void) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.onRefresh = onRefresh
        super.init()
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: "Claude usage")
            button.image?.isTemplate = true
        }
        rebuild()
    }

    private func rebuild() {
        let menu = NSMenu()
        menu.addItem(makeItem(title: "Refresh now", action: #selector(refresh)))
        menu.addItem(makeItem(title: "Open Claude usage page", action: #selector(openUsagePage)))
        menu.addItem(.separator())
        let toggle = makeItem(title: "Launch at login", action: #selector(toggleLaunchAtLogin))
        toggle.state = launchAtLoginEnabled ? .on : .off
        menu.addItem(toggle)
        menu.addItem(.separator())
        menu.addItem(makeItem(title: "Quit", action: #selector(quit)))
        statusItem.menu = menu
    }

    private func makeItem(title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func refresh() { onRefresh() }
    @objc private func openUsagePage() {
        if let url = URL(string: "https://claude.ai/settings/billing") { NSWorkspace.shared.open(url) }
    }
    @objc private func quit() { NSApplication.shared.terminate(nil) }

    private var launchAtLoginEnabled: Bool {
        if #available(macOS 13, *) { return SMAppService.mainApp.status == .enabled }
        return false
    }

    @objc private func toggleLaunchAtLogin() {
        guard #available(macOS 13, *) else { return }
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            Log.error("Launch-at-login toggle failed: \(error)")
        }
        rebuild()
    }
}
