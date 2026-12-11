// OverviewMenuBar.swift - the main menu bar item (CPU + GPU) and its panel with the remaining metrics
import AppKit

/// Shown while no per-metric items are enabled: the app starts without a window, so this item is the way in.
final class OverviewMenuBarItem {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    private static let font = Fonts.mono(11, weight: .medium)

    init(target: AnyObject, action: Selector) {
        let controller = OverviewPopoverController()
        controller.popover = popover
        popover.behavior = .transient
        popover.contentViewController = controller
        item.button?.font = Self.font
        item.button?.target = target
        item.button?.action = action
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    /// Percentages are padded to four digit-wide characters, so the title never changes width.
    static func title(_ s: Snapshot) -> String {
        "CPU " + WidgetKind.cpu.menuBarText(s) + "  GPU " + WidgetKind.gpu.menuBarText(s)
    }

    func update(_ s: Snapshot) { item.button?.title = Self.title(s) }
    func remove() { NSStatusBar.system.removeStatusItem(item) }
}

final class OverviewPopoverController: NSViewController {
    weak var popover: NSPopover?
    private let values = (0..<5).map { _ in FlashLabel("—", size: 12, mono: true) }

    static func rows(_ s: Snapshot, systemVolume: Volume?) -> [(title: String, value: String)] {
        func usage(_ used: UInt64, _ total: UInt64) -> String {
            guard total > 0 else { return "—" }
            return "\(Fmt.bytes(used)) / \(Fmt.bytes(total, precision: 0)) · \(Fmt.percent(100 * Double(used) / Double(total), precision: 0))"
        }
        return [
            (WidgetKind.cpu.title, Fmt.percent(s.cpu.total)),
            (WidgetKind.gpu.title, s.gpuUtil.map { Fmt.percent($0) } ?? "—"),
            (WidgetKind.memory.title, usage(s.mem.used, s.mem.total)),
            (L("Miejsce na dysku"), systemVolume.map { usage($0.used, $0.total) } ?? "—"),
            (WidgetKind.network.title, "↓ \(Fmt.rate(s.net.rxRate))  ↑ \(Fmt.rate(s.net.txRate))"),
        ]
    }

    override func loadView() {
        let root = ThemedView()
        view = root
        let lines = zip(Self.rows(Snapshot(), systemVolume: nil), values).map { row, value in
            hstack([Label.make(row.title, size: 12, dim: true), spacer(), value], spacing: 12)
        }
        let more = NSButton(title: L("action.more"), target: self, action: #selector(showMore))
        let settings = NSButton(title: L("Ustawienia…"), target: self, action: #selector(showSettings))
        let quit = NSButton(title: L("Zakończ"), target: NSApp, action: #selector(NSApplication.terminate(_:)))
        for b in [more, settings, quit] { b.bezelStyle = .rounded; b.controlSize = .small; b.font = Fonts.ui(11.5) }
        let buttons = hstack([more, settings, spacer(), quit], spacing: 8)
        let stack = vstack(lines + [buttons], spacing: 8)
        stack.setCustomSpacing(14, after: lines[lines.count - 1])
        stack.pin(to: root, insets: NSEdgeInsets(top: 14, left: 14, bottom: 12, right: 14))
        for line in lines + [buttons] { line.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        root.widthAnchor.constraint(equalToConstant: 320).isActive = true
        preferredContentSize = root.fittingSize
        NotificationCenter.default.addObserver(self, selector: #selector(snapshot(_:)), name: .snapshotUpdated, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func viewDidAppear() {
        super.viewDidAppear()
        refresh(Monitor.shared.latest)
    }

    @objc private func snapshot(_ n: Notification) {
        guard let s = n.object as? Snapshot, view.window?.isVisible == true else { return }
        refresh(s)
    }

    private func refresh(_ s: Snapshot) {
        let rows = Self.rows(s, systemVolume: Monitor.volumes().first { $0.mount == "/" })
        for (label, row) in zip(values, rows) { label.update(row.value, flash: false) }
    }

    @objc private func showMore() {
        popover?.performClose(nil)
        (NSApp.delegate as? AppDelegate)?.showMainWindow(nil)
    }

    @objc private func showSettings() {
        popover?.performClose(nil)
        (NSApp.delegate as? AppDelegate)?.openSettings()
    }
}
