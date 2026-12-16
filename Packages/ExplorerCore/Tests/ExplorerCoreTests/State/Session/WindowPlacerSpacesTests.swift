import Foundation
import Testing
@testable import ExplorerCore

extension WindowPlacerTests {
    /// TABS-G8: with "Displays have separate Spaces" off a window may straddle displays; rule
    /// (b) of the reachable-window invariant then uses the union of the visible frames, while the
    /// title band (a) still sits vertically on one display.
    struct SeparateSpacesOff {
        let minSize = WindowPlacer.Size(width: 480, height: 320)

        /// Two 1440 × 900 displays side by side (menu bar 25 pt on each, no Dock).
        static let left = PlacerScreen(
            uuid: "LEFT", name: "Left", frame: PlacerRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: PlacerRect(x: 0, y: 0, width: 1440, height: 875), backingScale: 2, isPrimary: true
        )
        static let right = PlacerScreen(
            uuid: "RIGHT", name: "Right", frame: PlacerRect(x: 1440, y: 0, width: 1440, height: 900),
            visibleFrame: PlacerRect(x: 1440, y: 0, width: 1440, height: 875), backingScale: 2
        )
        /// A display above the right one: it never reaches the height of a band on the left one.
        static let aboveRight = PlacerScreen(
            uuid: "ABOVE", name: "Above", frame: PlacerRect(x: 1440, y: 900, width: 1440, height: 900),
            visibleFrame: PlacerRect(x: 1440, y: 900, width: 1440, height: 875), backingScale: 2
        )
        static let sideBySide = [left, right]

        /// A 4400 pt window across both displays with both ends off-screen: 1440 pt of its band
        /// are on each display, less than the third (1466.7 pt) one display would need, 2880 pt in
        /// total.
        static let straddling = PlacerRect(x: -760, y: 200, width: 4400, height: 600)

        @Test func aStraddlingWindowSatisfiesTheInvariantOnlyWithSharedSpaces() {
            let frame = Self.straddling
            #expect(WindowPlacer.requiredVisibleBandWidth(forWindowWidth: frame.width) > 1440)
            #expect(!WindowPlacer.satisfiesInvariant(frame, screens: Self.sideBySide, minSize: minSize))
            #expect(!WindowPlacer.satisfiesInvariant(frame, screens: Self.sideBySide, minSize: minSize, screensHaveSeparateSpaces: true))
            #expect(WindowPlacer.satisfiesInvariant(frame, screens: Self.sideBySide, minSize: minSize, screensHaveSeparateSpaces: false))
            #expect(WindowPlacer.horizontalCoverage(of: WindowPlacer.titleBand(of: frame), screens: Self.sideBySide) == 2880)
        }

        /// The window that deliberately spans both displays is not moved (the bug of round 2);
        /// with separate Spaces it is pulled onto one display.
        @Test func clampKeepsAStraddlingWindowWhenDisplaysShareASpace() {
            let frame = Self.straddling
            #expect(WindowPlacer.clamp(frame, screens: Self.sideBySide, minSize: minSize, screensHaveSeparateSpaces: false) == frame)
            let separate = WindowPlacer.clamp(frame, screens: Self.sideBySide, minSize: minSize)
            #expect(separate != frame)
            #expect(WindowPlacer.satisfiesInvariant(separate, screens: Self.sideBySide, minSize: minSize))
        }

        /// (a) still applies: a straddling band under the menu bar moves down only; its
        /// horizontal placement and width stay.
        @Test func aStraddlingBandUnderTheMenuBarOnlyMovesDown() {
            let high = PlacerRect(x: -760, y: 300, width: 4400, height: 600)
            #expect(!WindowPlacer.satisfiesInvariant(high, screens: Self.sideBySide, minSize: minSize, screensHaveSeparateSpaces: false))
            let clamped = WindowPlacer.clamp(high, screens: Self.sideBySide, minSize: minSize, screensHaveSeparateSpaces: false)
            #expect(clamped.minX == high.minX)
            #expect(clamped.width == high.width)
            #expect(clamped.height == high.height)
            #expect(clamped.maxY == 875)
            #expect(WindowPlacer.satisfiesInvariant(clamped, screens: Self.sideBySide, minSize: minSize, screensHaveSeparateSpaces: false))
        }

        /// Only displays whose visible frame reaches the band's height count; parts beyond the
        /// outer edges never do.
        @Test func displaysThatDoNotReachTheBandDoNotCount() {
            let screens = [Self.left, Self.aboveRight]
            let frame = Self.straddling
            #expect(WindowPlacer.horizontalCoverage(of: WindowPlacer.titleBand(of: frame), screens: screens) == 1440)
            #expect(!WindowPlacer.satisfiesInvariant(frame, screens: screens, minSize: minSize, screensHaveSeparateSpaces: false))
            let clamped = WindowPlacer.clamp(frame, screens: screens, minSize: minSize, screensHaveSeparateSpaces: false)
            #expect(WindowPlacer.satisfiesInvariant(clamped, screens: screens, minSize: minSize, screensHaveSeparateSpaces: false))
            // Off every display: nothing counts.
            let away = PlacerRect(x: 5000, y: 200, width: 800, height: 600)
            #expect(WindowPlacer.horizontalCoverage(of: WindowPlacer.titleBand(of: away), screens: Self.sideBySide) == 0)
            #expect(!WindowPlacer.satisfiesInvariant(away, screens: Self.sideBySide, minSize: minSize, screensHaveSeparateSpaces: false))
        }

        /// A restored record of the exact arrangement keeps its straddling frame with shared
        /// Spaces and is fitted onto its display otherwise (TABS-G2 + TABS-G8).
        @Test func restoreKeepsAStraddlingSavedFrameWithSharedSpaces() {
            let frame = Self.straddling
            let record = PlacementRecord(frame: frame, on: Self.left)
            let shared = WindowPlacer.place(record: record, screens: Self.sideBySide, minSize: minSize, purpose: .sessionRestore,
                                            arrangementMatches: true, screensHaveSeparateSpaces: false)
            #expect(shared.frame == frame)
            #expect(shared.keptSavedFrame)
            let separate = WindowPlacer.place(record: record, screens: Self.sideBySide, minSize: minSize, purpose: .sessionRestore,
                                              arrangementMatches: true)
            #expect(!separate.keptSavedFrame)
            #expect(separate.frame.width <= 1440)
        }

        /// Property: every frame valid with separate Spaces stays valid with shared Spaces, and
        /// clamping with shared Spaces always yields a valid frame.
        @Test func sharedSpacesOnlyEverAllowMore() {
            var state: UInt64 = 0x9E37_79B9_7F4A_7C15
            func next(_ range: ClosedRange<Double>) -> Double {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                let unit = Double(state >> 11) / Double(UInt64(1) << 53)
                return (range.lowerBound + unit * (range.upperBound - range.lowerBound)).rounded()
            }
            let arrangements = [Self.sideBySide, [Self.left, Self.aboveRight], [Self.left, Self.right, Self.aboveRight]]
            for index in 0..<600 {
                let screens = arrangements[index % arrangements.count]
                let frame = PlacerRect(x: next(-3000...4000), y: next(-500...2200), width: next(200...6000), height: next(200...1600))
                if WindowPlacer.satisfiesInvariant(frame, screens: screens, minSize: minSize) {
                    #expect(WindowPlacer.satisfiesInvariant(frame, screens: screens, minSize: minSize, screensHaveSeparateSpaces: false), "\(frame)")
                }
                let clamped = WindowPlacer.clamp(frame, screens: screens, minSize: minSize, screensHaveSeparateSpaces: false)
                #expect(WindowPlacer.satisfiesInvariant(clamped, screens: screens, minSize: minSize, screensHaveSeparateSpaces: false), "\(frame) → \(clamped)")
            }
        }
    }
}
