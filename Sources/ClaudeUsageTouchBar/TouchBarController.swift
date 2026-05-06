import AppKit

final class TouchBarController: NSObject, NSTouchBarDelegate {
    static let identifier = NSTouchBarItem.Identifier("com.kshitiz.claudeusage.bars")

    private var item: NSCustomTouchBarItem?
    private var barsView: BarsView?
    private var touchBar: NSTouchBar?

    func install() {
        let item = NSCustomTouchBarItem(identifier: Self.identifier)
        let view = BarsView(frame: NSRect(x: 0, y: 0, width: 250, height: 30))
        item.view = view
        self.item = item
        self.barsView = view

        let tb = NSTouchBar()
        tb.delegate = self
        tb.defaultItemIdentifiers = [Self.identifier]
        self.touchBar = tb
        NSApplication.shared.touchBar = tb

        let installed = DFRBridge.setControlStripPresence(
            identifier: Self.identifier.rawValue,
            present: true
        )
        if !installed {
            Log.warn("Control Strip presence not set; item visible only when app is frontmost.")
        }
        DFRBridge.setSystemModalCloseBoxFront(true)
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard identifier == Self.identifier else { return nil }
        return item
    }
}
