import AppKit
import XCTest
import SysCore
@testable import Vitals

final class MenuBarPopoverTests: XCTestCase {
    private func withSavedPreferences(_ body: () throws -> Void) rethrows {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let keys = ["menuBarPopoverStyle", "menuBarSpanSeconds"]
        let previous = keys.map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in previous {
                if let value { defaults.set(value, forKey: key) }
                else { defaults.removeObject(forKey: key) }
            }
        }
        try body()
    }

    private func descendants(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(descendants)
    }

    func testExpandedPanelsKeepValueAndGraphAndRespondToStyleChanges() throws {
        try withSavedPreferences {
            for kind in WidgetKind.allCases {
                for detailed in [false, true] {
                    Prefs.shared.menuBarPopoverStyle = .both
                    let controller = ModulePopoverController(kind: kind, detailed: detailed)
                    let views = descendants(controller.view)
                    let graph = try XCTUnwrap(views.compactMap { $0 as? GraphView }.first)
                    let value = try XCTUnwrap(views.compactMap { $0 as? NSTextField }.first { $0.font?.pointSize == 20 })
                    for style in [ModulePopoverStyle.both, .graphOnly, .valueOnly, .both] {
                        Prefs.shared.menuBarPopoverStyle = style
                        XCTAssertEqual(graph.isHiddenOrHasHiddenAncestor, style == .valueOnly)
                        XCTAssertEqual(value.isHiddenOrHasHiddenAncestor, style == .graphOnly)
                        XCTAssertEqual(controller.preferredContentSize.width, detailed ? 360 : 330, accuracy: 0.1)
                        XCTAssertGreaterThan(controller.preferredContentSize.height, 0)
                    }
                    Prefs.shared.menuBarSpanSeconds = 120
                    XCTAssertEqual(graph.timeSpan, 120)
                }
            }
        }
    }

    func testOverviewTitleKeepsItsWidthAndShowsCPUAndGPU() {
        var low = Snapshot(), high = Snapshot()
        low.cpu.total = 3; low.gpu.device = 7
        high.cpu.total = 100; high.gpu.device = 100
        XCTAssertEqual(OverviewMenuBarItem.title(low), "CPU \u{2007}\u{2007}3%  GPU \u{2007}\u{2007}7%")
        XCTAssertEqual(OverviewMenuBarItem.title(high), "CPU 100%  GPU 100%")
        let font = Fonts.mono(11, weight: .medium)
        XCTAssertEqual(NSAttributedString(string: OverviewMenuBarItem.title(low), attributes: [.font: font]).size().width,
                       NSAttributedString(string: OverviewMenuBarItem.title(high), attributes: [.font: font]).size().width)
    }

    func testOverviewPanelShowsDiskSpaceUsed() {
        var raw = SCVolume()
        raw.total = 1000 << 30; raw.freeBytes = 600 << 30; raw.used = 400 << 30
        let rows = OverviewPopoverController.rows(Snapshot(), systemVolume: Volume(raw))
        XCTAssertEqual(rows.count, 5)
        XCTAssertEqual(rows[3].title, L("Miejsce na dysku"))
        XCTAssertTrue(rows[3].value.hasSuffix("40%"), rows[3].value)
        XCTAssertEqual(OverviewPopoverController.rows(Snapshot(), systemVolume: nil)[3].value, "—")
    }

    func testNetworkPanelListsMeasuredInterfaceRates() {
        withSavedPreferences {
            Prefs.shared.menuBarPopoverStyle = .both
            let controller = ModulePopoverController(kind: .network)
            let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 330, height: 300),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = controller.view
            window.orderFront(nil)
            defer { window.orderOut(nil) }
            var raw = SCInterface()
            raw.up = true
            withUnsafeMutableBytes(of: &raw.name) { $0.copyBytes(from: "en0".utf8) }
            withUnsafeMutableBytes(of: &raw.addrs) { $0.copyBytes(from: "192.0.2.1".utf8) }
            var itf = NetInterface(raw)
            itf.rxRate = 5120; itf.txRate = 7168
            var snapshot = Snapshot()
            snapshot.interfaces = [itf]
            NotificationCenter.default.post(name: .snapshotUpdated, object: snapshot)
            let texts = descendants(controller.view).compactMap { ($0 as? NSTextField)?.stringValue }
            XCTAssertTrue(texts.contains("↓ \(Fmt.rate(5120))  ↑ \(Fmt.rate(7168))"))
        }
    }

    func testExpandedNetworkPanelShowsLiveValueAndBothGraphSeries() throws {
        try withSavedPreferences {
            Prefs.shared.menuBarPopoverStyle = .both
            let controller = ModulePopoverController(kind: .network)
            let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 330, height: 300),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = controller.view
            window.orderFront(nil)
            defer { window.orderOut(nil) }
            let views = descendants(controller.view)
            let graph = try XCTUnwrap(views.compactMap { $0 as? GraphView }.first)
            let value = try XCTUnwrap(views.compactMap { $0 as? NSTextField }.first { $0.font?.pointSize == 20 })
            var snapshot = Snapshot()
            snapshot.net.rxRate = 1024
            snapshot.net.txRate = 2048
            NotificationCenter.default.post(name: .snapshotUpdated, object: snapshot)
            XCTAssertEqual(value.stringValue, Fmt.rate(3072))
            XCTAssertFalse(graph.isHidden)
            XCTAssertEqual(graph.seriesCount, 2)
            XCTAssertEqual(graph.lastValue, 1024)
            Prefs.shared.menuBarPopoverStyle = .graphOnly
            snapshot.net.rxRate = 4096
            NotificationCenter.default.post(name: .snapshotUpdated, object: snapshot)
            XCTAssertTrue(value.isHidden)
            XCTAssertEqual(graph.lastValue, 4096)
        }
    }
}
