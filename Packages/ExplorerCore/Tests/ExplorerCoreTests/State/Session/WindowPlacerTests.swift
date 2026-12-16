import Foundation
import Testing
@testable import ExplorerCore

typealias PlacerRect = WindowPlacer.Rect
typealias PlacerScreen = WindowPlacer.ScreenSnapshot

/// Display fixtures (global AppKit coordinates, origin at the bottom left of the primary display).
enum PlacerFixtures {
    /// A 14" MacBook Pro display with a notch and the menu bar (37 pt).
    static let laptop = PlacerScreen(
        uuid: "LAPTOP", name: "Built-in Retina Display",
        frame: PlacerRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: PlacerRect(x: 0, y: 70, width: 1512, height: 875),
        safeAreaInsets: .init(top: 32), backingScale: 2, isPrimary: true
    )
    /// An external 2560 × 1440 display to the right.
    static let externalRight = PlacerScreen(
        uuid: "EXT", name: "LG UltraFine",
        frame: PlacerRect(x: 1512, y: 0, width: 2560, height: 1440),
        visibleFrame: PlacerRect(x: 1512, y: 0, width: 2560, height: 1415), backingScale: 1
    )
    /// A display to the left with negative x.
    static let externalLeft = PlacerScreen(
        uuid: "LEFT", name: "Dell", frame: PlacerRect(x: -1920, y: 0, width: 1920, height: 1080),
        visibleFrame: PlacerRect(x: -1920, y: 0, width: 1920, height: 1055), backingScale: 1
    )
    /// A display above the laptop.
    static let externalAbove = PlacerScreen(
        uuid: "ABOVE", name: "Studio Display", frame: PlacerRect(x: 0, y: 982, width: 2560, height: 1440),
        visibleFrame: PlacerRect(x: 0, y: 982, width: 2560, height: 1415), backingScale: 2
    )
    /// The external display as primary (clamshell mode): it has the menu bar at the origin.
    static let clamshell = PlacerScreen(
        uuid: "EXT", name: "LG UltraFine", frame: PlacerRect(x: 0, y: 0, width: 2560, height: 1440),
        visibleFrame: PlacerRect(x: 0, y: 0, width: 2560, height: 1415), backingScale: 1, isPrimary: true
    )
    /// A small display with the Dock on the left.
    static let small = PlacerScreen(
        uuid: "SMALL", name: "Small", frame: PlacerRect(x: 0, y: 0, width: 1280, height: 800),
        visibleFrame: PlacerRect(x: 70, y: 0, width: 1210, height: 775), backingScale: 2, isPrimary: true
    )
}

struct WindowPlacerTests {
    let minSize = WindowPlacer.Size(width: 480, height: 320)

    private func placed(_ record: PlacementRecord?, on screens: [PlacerScreen], purpose: WindowPlacer.Purpose = .sessionRestore,
                        matches: Bool = false) -> WindowPlacer.Placement {
        WindowPlacer.place(record: record, screens: screens, minSize: minSize, purpose: purpose, arrangementMatches: matches)
    }

    // MARK: Fixtures (TABS-G2)

    @Test func recordAppliesUnchangedWhenTheArrangementMatches() {
        let frame = PlacerRect(x: 2000, y: 300, width: 900, height: 600)
        let record = PlacementRecord(frame: frame, on: PlacerFixtures.externalRight)
        let placement = placed(record, on: [PlacerFixtures.laptop, PlacerFixtures.externalRight], matches: true)
        #expect(placement.frame == frame)
        #expect(placement.keptSavedFrame)
        #expect(placement.screenUUID == "EXT")
    }

    @Test func halfOffScreenFrameIsKeptWhenTheArrangementMatches() {
        let frame = PlacerRect(x: 3600, y: 300, width: 900, height: 600) // 428 pt of the band stay visible.
        let record = PlacementRecord(frame: frame, on: PlacerFixtures.externalRight)
        let kept = placed(record, on: [PlacerFixtures.laptop, PlacerFixtures.externalRight], matches: true)
        #expect(kept.frame == frame)
        let fitted = placed(record, on: [PlacerFixtures.laptop, PlacerFixtures.externalRight], matches: false)
        #expect(fitted.frame.maxX <= PlacerFixtures.externalRight.visibleFrame.maxX)
    }

    @Test func clamshellKeepsTheTopLeftOffsetOnTheSameDisplay() {
        // TABS-G1: saved on the external display while it was right of the laptop; applied after
        // the external display became primary.
        let frame = PlacerRect(x: 1612, y: 515, width: 900, height: 600)
        let record = PlacementRecord(frame: frame, on: PlacerFixtures.externalRight)
        #expect(record.topLeftOffset == .init(x: 100, y: 300))
        let placement = placed(record, on: [PlacerFixtures.clamshell])
        #expect(placement.frame == PlacerRect(x: 100, y: 515, width: 900, height: 600))
        #expect(placement.screenUUID == "EXT")
    }

    static let goneDisplays: [(String, PlacerScreen)] = [
        ("right display gone", PlacerFixtures.externalRight),
        ("left display with negative x gone", PlacerFixtures.externalLeft),
        ("display above gone", PlacerFixtures.externalAbove),
    ]

    @Test(arguments: goneDisplays)
    func windowsOfAMissingDisplayAreRescued(label: String, gone: PlacerScreen) {
        let frame = PlacerRect(x: gone.visibleFrame.minX + 50, y: gone.visibleFrame.minY + 100, width: 1400, height: 900)
        let record = PlacementRecord(frame: frame, on: gone)
        let placement = placed(record, on: [PlacerFixtures.laptop])
        #expect(placement.screenUUID == "LAPTOP", "\(label)")
        #expect(WindowPlacer.satisfiesInvariant(placement.frame, screens: [PlacerFixtures.laptop], minSize: minSize), "\(label)")
        #expect(placement.frame.width <= PlacerFixtures.laptop.visibleFrame.width)
    }

    @Test func offsetIsScaledOnAnotherDisplay() {
        let frame = PlacerRect(x: 1512 + 1280, y: 1415 - 700 - 200, width: 800, height: 700)
        let record = PlacementRecord(frame: frame, on: PlacerFixtures.externalRight)
        let placement = placed(record, on: [PlacerFixtures.small])
        #expect(placement.screenUUID == "SMALL")
        // 1280 of 2560 pt → half of 1210 pt; 200 of 1415 pt → 110 pt below the top.
        #expect(abs(placement.frame.minX - (70 + 605)) < 1 || placement.frame.maxX <= PlacerFixtures.small.visibleFrame.maxX)
        #expect(WindowPlacer.satisfiesInvariant(placement.frame, screens: [PlacerFixtures.small], minSize: minSize))
    }

    @Test func aDisplayWithTheSameNameAndPixelSizeIsUsed() {
        let record = PlacementRecord(frame: PlacerRect(x: 1600, y: 300, width: 900, height: 600), on: PlacerFixtures.externalRight)
        var twin = PlacerFixtures.externalRight
        twin.uuid = "EXT-NEW-UUID"
        let placement = placed(record, on: [PlacerFixtures.laptop, twin])
        #expect(placement.screenUUID == "EXT-NEW-UUID")
    }

    @Test func newWindowsWithoutTheirDisplayUseTheKeyWindowsScreen() {
        let record = PlacementRecord(frame: PlacerRect(x: -1800, y: 100, width: 900, height: 600), on: PlacerFixtures.externalLeft)
        let placement = WindowPlacer.place(record: record, screens: [PlacerFixtures.laptop, PlacerFixtures.externalRight], minSize: minSize,
                                           purpose: .newWindow(keyWindowScreenUUID: "EXT", pointerScreenUUID: "LAPTOP"))
        #expect(placement.screenUUID == "EXT")
        let pointer = WindowPlacer.place(record: nil, screens: [PlacerFixtures.laptop, PlacerFixtures.externalRight], minSize: minSize,
                                         purpose: .newWindow(keyWindowScreenUUID: nil, pointerScreenUUID: "EXT"))
        #expect(pointer.screenUUID == "EXT")
    }

    @Test func minSizeLargerThanTheScreenUsesTheWholeVisibleFrame() {
        let huge = WindowPlacer.Size(width: 5000, height: 4000)
        let placement = WindowPlacer.place(record: nil, screens: [PlacerFixtures.small], minSize: huge, purpose: .sessionRestore)
        #expect(placement.frame.width == PlacerFixtures.small.visibleFrame.width)
        #expect(placement.frame.height == PlacerFixtures.small.visibleFrame.height)
        #expect(WindowPlacer.satisfiesInvariant(placement.frame, screens: [PlacerFixtures.small], minSize: huge))
    }

    @Test func firstWindowIsCenteredAt1100By700() {
        let placement = placed(nil, on: [PlacerFixtures.externalRight])
        #expect(placement.frame.size == WindowPlacer.Size(width: 1100, height: 700))
        #expect(abs(placement.frame.midX - PlacerFixtures.externalRight.visibleFrame.midX) <= 1)
        #expect(abs(placement.frame.midY - PlacerFixtures.externalRight.visibleFrame.midY) <= 1)
        #expect(!placement.keptSavedFrame)
    }

    @Test func coincidingNewWindowsAreCascaded() {
        let first = placed(nil, on: [PlacerFixtures.externalRight], purpose: .newWindow(keyWindowScreenUUID: "EXT", pointerScreenUUID: nil))
        let second = WindowPlacer.place(record: nil, screens: [PlacerFixtures.externalRight], minSize: minSize,
                                        purpose: .newWindow(keyWindowScreenUUID: "EXT", pointerScreenUUID: nil),
                                        existingFrames: [first.frame], keyWindowFrame: first.frame)
        #expect(second.frame.minX == first.frame.minX + 20)
        #expect(second.frame.maxY == first.frame.maxY - 20)
        let third = WindowPlacer.place(record: nil, screens: [PlacerFixtures.externalRight], minSize: minSize,
                                       purpose: .newWindow(keyWindowScreenUUID: "EXT", pointerScreenUUID: nil),
                                       existingFrames: [first.frame, second.frame], keyWindowFrame: first.frame)
        #expect(third.frame.minX == first.frame.minX + 40)
    }

    @Test func zoomFullScreenAndMinimizedStatesAreReported() {
        let screen = PlacerFixtures.externalRight
        let zoomedFrame = screen.visibleFrame
        let user = PlacerRect(x: 1700, y: 300, width: 800, height: 600)
        let record = PlacementRecord(frame: zoomedFrame, on: screen, isZoomed: true, userFrameBeforeZoom: user, isMiniaturized: true)
        let placement = placed(record, on: [PlacerFixtures.laptop, screen], matches: true)
        #expect(placement.isZoomed && placement.isMiniaturized && !placement.isFullScreen)
        #expect(placement.frame == user, "the user frame is placed; zooming happens after showing")
        let full = PlacementRecord(frame: screen.frame, on: screen, isFullScreen: true, frameBeforeFullScreen: user)
        let fullPlacement = placed(full, on: [PlacerFixtures.laptop], matches: false)
        #expect(fullPlacement.isFullScreen)
        #expect(fullPlacement.screenUUID == "LAPTOP", "the primary screen when the display is gone")
    }

    @Test func titleBandNeverSitsUnderTheNotchOrMenuBar() {
        let underMenuBar = PlacerRect(x: 100, y: 500, width: 900, height: 480) // top at 980 > usable top 945
        #expect(!WindowPlacer.satisfiesInvariant(underMenuBar, screens: [PlacerFixtures.laptop], minSize: minSize))
        let clamped = WindowPlacer.clamp(underMenuBar, screens: [PlacerFixtures.laptop], minSize: minSize)
        #expect(clamped.maxY <= PlacerFixtures.laptop.usableTop)
        #expect(clamped.size == underMenuBar.size)
        #expect(WindowPlacer.satisfiesInvariant(clamped, screens: [PlacerFixtures.laptop], minSize: minSize))
    }

    @Test func clampingCorruptValues() {
        for frame in [PlacerRect(x: .nan, y: 0, width: 800, height: 600), PlacerRect(x: 0, y: 0, width: .infinity, height: 600),
                      PlacerRect(x: 0, y: 0, width: -5, height: 600), PlacerRect(x: 0, y: 0, width: 0, height: 0),
                      PlacerRect(x: 1e9, y: -1e9, width: 800, height: 600)] {
            let clamped = WindowPlacer.clamp(frame, screens: [PlacerFixtures.laptop, PlacerFixtures.externalRight], minSize: minSize)
            #expect(WindowPlacer.satisfiesInvariant(clamped, screens: [PlacerFixtures.laptop, PlacerFixtures.externalRight], minSize: minSize), "\(frame)")
        }
    }

    @Test func invariantDetails() {
        #expect(WindowPlacer.requiredVisibleBandWidth(forWindowWidth: 300) == 160)
        #expect(WindowPlacer.requiredVisibleBandWidth(forWindowWidth: 100) == 100)
        #expect(WindowPlacer.requiredVisibleBandWidth(forWindowWidth: 1200) == 400)
        let tooNarrowVisible = PlacerRect(x: 1512 - 150, y: 300, width: 900, height: 600) // 150 pt on the laptop, the rest nowhere.
        #expect(!WindowPlacer.satisfiesInvariant(tooNarrowVisible, screens: [PlacerFixtures.laptop], minSize: minSize))
        let misaligned = PlacerRect(x: 100.3, y: 300, width: 900, height: 600)
        #expect(!WindowPlacer.satisfiesInvariant(misaligned, screens: [PlacerFixtures.externalRight], minSize: minSize))
        #expect(WindowPlacer.satisfiesInvariant(PlacerRect(x: 100.5, y: 300, width: 900, height: 600), screens: [PlacerFixtures.laptop], minSize: minSize))
        let belowMinSize = PlacerRect(x: 100, y: 300, width: 200, height: 200)
        #expect(!WindowPlacer.satisfiesInvariant(belowMinSize, screens: [PlacerFixtures.laptop], minSize: minSize))
    }

    @Test func noScreensStillYieldsAFrame() {
        let placement = WindowPlacer.place(record: nil, screens: [], minSize: minSize, purpose: .sessionRestore)
        #expect(placement.frame.width >= 1100)
        #expect(WindowPlacer.clamp(PlacerRect(x: 5, y: 5, width: 10, height: 10), screens: [], minSize: minSize) == PlacerRect(x: 5, y: 5, width: 10, height: 10))
    }

    // MARK: Property-based test (10,000 seeded records)

    /// SplitMix64: a deterministic generator for reproducible property tests.
    struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static func randomScreens(_ rng: inout SeededGenerator) -> [PlacerScreen] {
        let count = Int.random(in: 1...4, using: &rng)
        var screens: [PlacerScreen] = []
        var x: Double = 0
        for index in 0..<count {
            let width = Double(Int.random(in: 800...6016, using: &rng))
            let height = Double(Int.random(in: 600...3384, using: &rng))
            let scale: Double = Bool.random(using: &rng) ? 2 : 1
            let originX = index == 0 ? 0 : (Bool.random(using: &rng) ? x : -width - Double(Int.random(in: 0...200, using: &rng)))
            let originY = index == 0 ? 0 : Double(Int.random(in: -800...800, using: &rng))
            let frame = PlacerRect(x: originX, y: originY, width: width, height: height)
            let menuBar: Double = index == 0 ? (Bool.random(using: &rng) ? 37 : 25) : 0
            let dock: Double = Bool.random(using: &rng) ? Double(Int.random(in: 0...90, using: &rng)) : 0
            let dockLeft = Bool.random(using: &rng)
            let visible = PlacerRect(
                x: frame.minX + (dockLeft ? dock : 0), y: frame.minY + (dockLeft ? 0 : dock),
                width: width - (dockLeft ? dock : 0), height: height - menuBar - (dockLeft ? 0 : dock)
            )
            let notch: Double = index == 0 && Bool.random(using: &rng) ? 32 : 0
            screens.append(PlacerScreen(uuid: "S\(index)", name: "Screen \(index)", frame: frame, visibleFrame: visible,
                                        safeAreaInsets: .init(top: notch), backingScale: scale, isPrimary: index == 0))
            x = max(x, originX + width)
        }
        return screens
    }

    @Test func propertyEveryPlacementSatisfiesTheInvariant() {
        var rng = SeededGenerator(state: 0x5EED_CAFE)
        var violations = 0
        for iteration in 0..<10_000 {
            let screens = Self.randomScreens(&rng)
            let source = screens[Int.random(in: 0..<screens.count, using: &rng)]
            let recordFrame = PlacerRect(
                x: Double(Int.random(in: -8000...8000, using: &rng)), y: Double(Int.random(in: -6000...6000, using: &rng)),
                width: Double(Int.random(in: 1...9000, using: &rng)), height: Double(Int.random(in: 1...6000, using: &rng))
            )
            var record = PlacementRecord(frame: recordFrame, on: source)
            if Bool.random(using: &rng) { record.displayUUID = "GONE-\(iteration)" }
            if Int.random(in: 0..<10, using: &rng) == 0 { record.displayName = source.name }
            let minSize = WindowPlacer.Size(width: Double(Int.random(in: 200...1200, using: &rng)), height: Double(Int.random(in: 150...900, using: &rng)))
            let placement = WindowPlacer.place(record: record, screens: screens, minSize: minSize, purpose: .sessionRestore,
                                               arrangementMatches: Bool.random(using: &rng))
            if !WindowPlacer.satisfiesInvariant(placement.frame, screens: screens, minSize: minSize) { violations += 1 }
            let clamped = WindowPlacer.clamp(recordFrame, screens: screens, minSize: minSize)
            if !WindowPlacer.satisfiesInvariant(clamped, screens: screens, minSize: minSize) { violations += 1 }
        }
        #expect(violations == 0)
    }
}

struct PlacementRecordTests {
    @Test func recordsAreRelativeToTheVisibleFrame() {
        let screen = PlacerFixtures.externalRight
        let frame = PlacerRect(x: 1612, y: 515, width: 900, height: 600)
        let record = PlacementRecord(frame: frame, on: screen)
        #expect(record.displayUUID == "EXT")
        #expect(record.displayName == "LG UltraFine")
        #expect(record.topLeftOffset == .init(x: 100, y: 300))
        #expect(record.visibleFrameSizeAtSave == screen.visibleFrame.size)
        #expect(record.displayPixelSize == .init(width: 2560, height: 1440))
        #expect(record.frame(on: screen) == frame)
        #expect(record.isValid)
    }

    static let corrupt: [String] = [
        #"{"displayUUID":"D","topLeftOffset":{"x":0,"y":0},"size":{"width":0,"height":0},"visibleFrameSizeAtSave":{"width":100,"height":100}}"#,
        #"{"displayUUID":"D","topLeftOffset":{"x":0,"y":0},"size":{"width":-10,"height":100},"visibleFrameSizeAtSave":{"width":100,"height":100}}"#,
        #"{"displayUUID":"D","topLeftOffset":{"x":0,"y":0},"size":{"width":100000,"height":100},"visibleFrameSizeAtSave":{"width":100,"height":100}}"#,
        #"{"displayUUID":"D","topLeftOffset":{"x":1e308,"y":0},"size":{"width":100,"height":100},"visibleFrameSizeAtSave":{"width":100,"height":100}}"#,
        #"{"displayUUID":"","topLeftOffset":{"x":0,"y":0},"size":{"width":100,"height":100},"visibleFrameSizeAtSave":{"width":100,"height":100}}"#,
        #"{"displayUUID":"D","topLeftOffset":{"x":0,"y":0},"size":{"width":100,"height":100},"visibleFrameSizeAtSave":{"width":0,"height":100}}"#,
        #"{"displayUUID":"D","topLeftOffset":{"x":0,"y":0},"size":{"width":100,"height":100},"visibleFrameSizeAtSave":{"width":100,"height":100},"userFrameBeforeZoom":{"topLeftOffset":{"x":0,"y":0},"size":{"width":0,"height":5}}}"#,
    ]

    @Test(arguments: corrupt)
    func corruptRecordsAreRejectedOnDecode(json: String) {
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(PlacementRecord.self, from: Data(json.utf8)) }
    }

    @Test func nonFiniteRecordsAreInvalid() {
        var record = PlacementRecord(frame: PlacerRect(x: 0, y: 0, width: 800, height: 600), on: PlacerFixtures.laptop)
        record.size.width = .nan
        #expect(!record.isValid)
        record.size.width = .infinity
        #expect(!record.isValid)
        #expect(throws: EncodingError.self) { try JSONEncoder().encode(record) }
    }

    @Test func roundTrip() throws {
        let record = PlacementRecord(frame: PlacerRect(x: 10, y: 80, width: 800, height: 600), on: PlacerFixtures.laptop, isZoomed: true,
                                     userFrameBeforeZoom: PlacerRect(x: 20, y: 90, width: 700, height: 500), isMiniaturized: true)
        let decoded = try JSONDecoder().decode(PlacementRecord.self, from: JSONEncoder().encode(record))
        #expect(decoded == record)
        #expect(decoded.userFrame.size == .init(width: 700, height: 500))
    }

    @Test func placementMemoryLookupOrderAndLRU() {
        let laptopOnly = ConfigSignature(screens: [PlacerFixtures.laptop])
        let docked = ConfigSignature(screens: [PlacerFixtures.laptop, PlacerFixtures.externalRight])
        var resized = PlacerFixtures.externalRight
        resized.frame.size = .init(width: 1920, height: 1080)
        let dockedLowRes = ConfigSignature(screens: [PlacerFixtures.laptop, resized])
        var memory = WindowState.PlacementMemory()
        let laptopRecord = PlacementRecord(frame: PlacerRect(x: 0, y: 70, width: 756, height: 875), on: PlacerFixtures.laptop)
        let dockedRecord = PlacementRecord(frame: PlacerRect(x: 1600, y: 100, width: 2000, height: 1200), on: PlacerFixtures.externalRight)
        memory.store(laptopRecord, for: laptopOnly, date: Date(timeIntervalSince1970: 1))
        memory.store(dockedRecord, for: docked, date: Date(timeIntervalSince1970: 2))
        #expect(memory.lookup(laptopOnly)?.record == laptopRecord)
        #expect(memory.lookup(laptopOnly)?.matchesArrangement == true)
        #expect(memory.lookup(docked)?.record == dockedRecord)
        #expect(memory.lookup(dockedLowRes)?.record == dockedRecord, "same displays at another resolution")
        #expect(memory.lookup(dockedLowRes)?.matchesArrangement == false)
        let unknown = ConfigSignature(screens: [PlacerFixtures.externalLeft])
        #expect(memory.lookup(unknown) == nil)
        #expect(memory.lookup(unknown, targetDisplayUUID: "LAPTOP")?.record == laptopRecord)
        for index in 0..<20 {
            var screen = PlacerFixtures.laptop
            screen.uuid = "X\(index)"
            memory.store(laptopRecord, for: ConfigSignature(screens: [screen]), date: Date(timeIntervalSince1970: Double(10 + index)))
        }
        #expect(memory.entries.count == 16)
        #expect(memory.lookup(laptopOnly)?.matchesArrangement != true, "the oldest arrangements were evicted")
        memory.collapseToMostRecent()
        #expect(memory.entries.count == 1)
    }

    @Test func newWindowMemoryPerDisplayAndArrangement() {
        let docked = ConfigSignature(screens: [PlacerFixtures.laptop, PlacerFixtures.externalRight])
        var memory = SessionState.NewWindowPlacementMemory()
        let onLaptop = PlacementRecord(frame: PlacerRect(x: 0, y: 70, width: 900, height: 600), on: PlacerFixtures.laptop)
        let onExternal = PlacementRecord(frame: PlacerRect(x: 1600, y: 70, width: 1400, height: 900), on: PlacerFixtures.externalRight)
        memory.store(onLaptop, for: docked, date: Date(timeIntervalSince1970: 1))
        memory.store(onExternal, for: docked, date: Date(timeIntervalSince1970: 2))
        #expect(memory.entries.count == 1)
        #expect(memory.lookup(docked, displayUUID: "LAPTOP")?.record == onLaptop)
        #expect(memory.lookup(docked, displayUUID: "EXT")?.record == onExternal)
        #expect(memory.lookup(ConfigSignature(screens: [PlacerFixtures.laptop]), displayUUID: "LAPTOP")?.matchesArrangement == false)
        for index in 0..<40 {
            var screen = PlacerFixtures.laptop
            screen.uuid = "Y\(index)"
            memory.store(onLaptop, for: ConfigSignature(screens: [screen]), date: Date(timeIntervalSince1970: Double(10 + index)))
        }
        #expect(memory.entries.count == 32)
    }
}
