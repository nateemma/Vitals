import XCTest
@testable import Vitals

final class ThemeTests: XCTestCase {
    func testColorBlindSafePaletteUsesTolColorsAndKeepsBackgrounds() {
        for base in [Palette.dark, Palette.light] {
            let p = base.colorBlindSafe()
            XCTAssertTrue(p.isColorBlindSafe)
            XCTAssertFalse(p.isPhosphor)
            XCTAssertEqual(p.windowBg, base.windowBg)
            XCTAssertEqual(p.text, base.text)
            XCTAssertEqual([p.good, p.warn, p.bad], [Tol.cyan, Tol.yellow, Tol.red])
            let tol: Set<NSColor> = [Tol.blue, Tol.cyan, Tol.green, Tol.yellow, Tol.red, Tol.grey]
            for s in [Subsystem.cpu, .memory, .gpu, .npu, .disk, .network, .energy, .thermal] {
                XCTAssertTrue(tol.contains(p.accent(s)), "\(s) is not a Tol colour")
            }
        }
    }

    func testColorBlindSafeModeHasNoPhosphorHue() {
        XCTAssertNil(DisplayMode.colorBlind.hue)
        XCTAssertEqual(DisplayMode.colorBlind.rawValue, 5, "saved raw values of earlier modes must not shift")
    }
}
