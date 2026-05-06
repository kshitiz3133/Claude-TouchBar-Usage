import AppKit
import ClaudeUsageCore

final class BarsView: NSView {
    private let fiveHourBar = BarLayer()
    private let sevenDayBar = BarLayer()
    private let fiveHourLabel = makeLabel()
    private let sevenDayLabel = makeLabel()
    private var showingResetTime = false
    private var resetRevertTimer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        [fiveHourBar, sevenDayBar].forEach { layer?.addSublayer($0) }
        addSubview(fiveHourLabel)
        addSubview(sevenDayLabel)
        layoutBars()

        let click = NSClickGestureRecognizer(target: self, action: #selector(didClick))
        addGestureRecognizer(click)

        NotificationCenter.default.addObserver(self, selector: #selector(usageChanged),
                                               name: .usageDidUpdate, object: nil)
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() { super.layout(); layoutBars() }

    private func layoutBars() {
        let h: CGFloat = 8
        let pad: CGFloat = 4
        let labelW: CGFloat = 36
        let totalW = bounds.width
        guard totalW > 0 else { return }
        let barW = max(20, (totalW - 3 * pad - 2 * labelW) / 2)

        fiveHourBar.frame = CGRect(x: 0, y: bounds.midY - h/2, width: barW, height: h)
        fiveHourLabel.frame = CGRect(x: barW + pad, y: 0, width: labelW, height: bounds.height)
        let rightX = barW + pad + labelW + pad
        sevenDayBar.frame = CGRect(x: rightX, y: bounds.midY - h/2, width: barW, height: h)
        sevenDayLabel.frame = CGRect(x: rightX + barW + pad, y: 0, width: labelW, height: bounds.height)

        fiveHourBar.cornerRadius = h/2
        sevenDayBar.cornerRadius = h/2
    }

    @objc private func usageChanged() {
        DispatchQueue.main.async { [weak self] in self?.render() }
    }

    private func render() {
        let store = UsageStore.shared
        if store.idle {
            fiveHourBar.apply(percent: 0, dim: 0.3, gray: true)
            sevenDayBar.apply(percent: 0, dim: 0.3, gray: true)
            fiveHourLabel.stringValue = "—"
            sevenDayLabel.stringValue = "—"
            return
        }
        let dim: Float = (store.lastError != nil) ? 0.5 : 1.0
        if let usage = store.lastGood {
            fiveHourBar.apply(percent: usage.fiveHour.utilization, dim: dim)
            sevenDayBar.apply(percent: usage.sevenDay.utilization, dim: dim)
            if showingResetTime {
                fiveHourLabel.stringValue = formatReset(usage.fiveHour.resetsAt)
                sevenDayLabel.stringValue = formatReset(usage.sevenDay.resetsAt)
            } else {
                fiveHourLabel.stringValue = String(format: "%.0f%%", usage.fiveHour.utilization)
                sevenDayLabel.stringValue = String(format: "%.0f%%", usage.sevenDay.utilization)
            }
        } else {
            fiveHourBar.apply(percent: 0, dim: 0.5, gray: true)
            sevenDayBar.apply(percent: 0, dim: 0.5, gray: true)
            fiveHourLabel.stringValue = "?"
            sevenDayLabel.stringValue = "?"
        }
    }

    private func formatReset(_ date: Date?) -> String {
        guard let date else { return "—" }
        let secs = max(0, Int(date.timeIntervalSinceNow))
        let h = secs / 3600
        let m = (secs % 3600) / 60
        return h > 0 ? "\(h)h\(m)m" : "\(m)m"
    }

    @objc private func didClick() {
        showingResetTime.toggle()
        render()
        resetRevertTimer?.invalidate()
        if showingResetTime {
            resetRevertTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
                self?.showingResetTime = false
                self?.render()
            }
        }
    }

    private static func makeLabel() -> NSTextField {
        let l = NSTextField(labelWithString: "")
        l.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        l.alignment = .left
        l.textColor = .labelColor
        l.backgroundColor = .clear
        l.isBezeled = false; l.isEditable = false; l.isBordered = false
        return l
    }
}

private final class BarLayer: CALayer {
    private let fill = CALayer()
    override init() {
        super.init()
        backgroundColor = NSColor.darkGray.withAlphaComponent(0.4).cgColor
        addSublayer(fill)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSublayers() {
        super.layoutSublayers()
        fill.cornerRadius = bounds.height / 2
    }

    func apply(percent: Double, dim: Float, gray: Bool = false) {
        let p = max(0, min(100, percent)) / 100.0
        fill.frame = CGRect(x: 0, y: 0, width: bounds.width * CGFloat(p), height: bounds.height)
        let semantic = ThresholdColor.semantic(for: percent)
        let color: NSColor = gray ? .gray :
            (semantic == .green ? .systemGreen : semantic == .yellow ? .systemYellow : .systemRed)
        fill.backgroundColor = color.cgColor
        opacity = dim
    }
}
