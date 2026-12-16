import Foundation
import Testing
@testable import ExplorerCore

struct ConfigSignatureTests {
    /// FIPS 180-4 / NIST test vectors.
    static let vectors: [(String, String)] = [
        ("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
        ("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
        ("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq", "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"),
        ("The quick brown fox jumps over the lazy dog", "d7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592"),
    ]

    @Test(arguments: vectors)
    func sha256Vectors(input: String, digest: String) {
        #expect(ConfigSignature.sha256Hex(Data(input.utf8)) == digest)
    }

    @Test func sha256OfAMillionAs() {
        #expect(ConfigSignature.sha256Hex(Data(repeating: 0x61, count: 1_000_000)) == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    }

    @Test func signatureIgnoresScreenOrderButNotArrangement() {
        let a = ConfigSignature(screens: [PlacerFixtures.laptop, PlacerFixtures.externalRight])
        let b = ConfigSignature(screens: [PlacerFixtures.externalRight, PlacerFixtures.laptop])
        #expect(a == b)
        #expect(a.rawValue.count == 64)
        #expect(a.displaySet == ["EXT", "LAPTOP"])
        var moved = PlacerFixtures.externalRight
        moved.frame.origin = .init(x: -2560, y: 0)
        let c = ConfigSignature(screens: [PlacerFixtures.laptop, moved])
        #expect(c != a)
        #expect(c.hasSameDisplays(as: a))
        var scaled = PlacerFixtures.externalRight
        scaled.backingScale = 2
        #expect(ConfigSignature(screens: [PlacerFixtures.laptop, scaled]) != a)
        #expect(ConfigSignature(screens: [PlacerFixtures.laptop]) != a)
        #expect(!ConfigSignature(screens: [PlacerFixtures.laptop]).hasSameDisplays(as: a))
    }

    @Test func originsAreRelativeToThePrimaryScreen() {
        // The same physical arrangement with a shifted global origin has the same signature.
        var laptop = PlacerFixtures.laptop
        var external = PlacerFixtures.externalRight
        let first = ConfigSignature(screens: [laptop, external])
        laptop.frame.origin = .init(x: 100, y: 50)
        external.frame.origin = .init(x: 1612, y: 50)
        #expect(ConfigSignature(screens: [laptop, external]) == first)
    }
}

struct TabStripMetricsTests {
    static let widthCases: [(Double, Int)] = [
        (1000, 1), (1000, 2), (1000, 7), (1000, 50), (180, 1), (240, 1), (500, 3), (100, 1), (0, 4), (2400, 10),
    ]

    @Test(arguments: widthCases)
    func tabWidthRule(available: Double, count: Int) {
        #expect(TabStripMetrics.tabWidth(availableWidth: available, count: count) == min(max(available / Double(count), 100), 240))
    }

    @Test func metrics() {
        #expect(TabStripMetrics.tabHeight == 32)
        #expect(TabStripMetrics.buttonWidth == 32 && TabStripMetrics.buttonHeight == 24)
        #expect(TabStripMetrics.minimumTabWidth == 100 && TabStripMetrics.maximumTabWidth == 240)
        #expect(TabStripMetrics.scrollStep == 50)
    }

    @Test func layoutWithoutOverflow() {
        let layout = TabStripMetrics.layout(stripWidth: 1000, count: 3)
        #expect(!layout.overflows)
        #expect(layout.tabWidth == 240)
        #expect(layout.tabs.map(\.x) == [0, 240, 480])
        #expect(layout.contentWidth == 720)
        #expect(layout.addButtonX == TabStripMetrics.padding + 720)
    }

    @Test func layoutWithOverflow() {
        let layout = TabStripMetrics.layout(stripWidth: 1000, count: 50)
        #expect(layout.overflows)
        #expect(layout.tabWidth == 100)
        #expect(layout.contentWidth == 5000)
        #expect(layout.visibleWidth == 1000 - 32 - 8 - 64)
        let reveal = TabStripMetrics.scrollOffset(toReveal: 20, in: layout, currentOffset: 0)
        #expect(reveal == 2100 - layout.visibleWidth)
        #expect(TabStripMetrics.scrollOffset(toReveal: 0, in: layout, currentOffset: reveal) == 0)
        #expect(TabStripMetrics.scrollOffset(toReveal: 49, in: layout, currentOffset: 0) == 5000 - layout.visibleWidth)
    }

    @Test func dragReservesExactlyOneExtraTabWidth() {
        let plain = TabStripMetrics.layout(stripWidth: 1000, count: 5)
        let dragging = TabStripMetrics.layout(stripWidth: 1000, count: 5, reserveGapAt: 2)
        #expect(dragging.tabWidth == TabStripMetrics.tabWidth(availableWidth: 1000 - 40, count: 6))
        #expect(dragging.gap == .init(x: 2 * dragging.tabWidth, width: dragging.tabWidth))
        #expect(dragging.tabs.count == 5)
        #expect(dragging.tabs[2].x == 3 * dragging.tabWidth)
        #expect(dragging.contentWidth == 6 * dragging.tabWidth)
        #expect(plain.gap == nil)
        let atEnd = TabStripMetrics.layout(stripWidth: 1000, count: 2, reserveGapAt: 9)
        #expect(atEnd.gap?.x == 2 * atEnd.tabWidth)
    }

    @Test func frozenWidthWhileClosingWithThePointer() {
        let frozen = TabStripMetrics.layout(stripWidth: 1000, count: 2, frozenTabWidth: 130)
        #expect(frozen.tabWidth == 130)
        #expect(TabStripMetrics.layout(stripWidth: 1000, count: 2, frozenTabWidth: 20).tabWidth == 100)
    }

    /// A11Y-G083: the tab strip passes the minimum width scaled with the text size; tabs never
    /// get narrower than it, more tabs overflow sooner, and the maximum never drops below it.
    @Test func aScaledMinimumWidthKeepsTabsWideEnoughForLargerText() {
        #expect(TabStripMetrics.tabWidth(availableWidth: 1000, count: 10, minimumTabWidth: 150) == 150)
        #expect(TabStripMetrics.tabWidth(availableWidth: 1000, count: 2, minimumTabWidth: 150) == 240)
        #expect(TabStripMetrics.tabWidth(availableWidth: 1000, count: 2, minimumTabWidth: 250) == 250, "the maximum follows a larger minimum")
        #expect(TabStripMetrics.tabWidth(availableWidth: 1000, count: 10) == 100, "the default is the WinUI minimum")
        // 8 tabs fit at 100 pt in a 1000 pt strip (960 pt for tabs) but overflow at 150 pt.
        let plain = TabStripMetrics.layout(stripWidth: 1000, count: 8)
        #expect(!plain.overflows && plain.tabWidth == 120)
        let scaled = TabStripMetrics.layout(stripWidth: 1000, count: 8, minimumTabWidth: 150)
        #expect(scaled.overflows)
        #expect(scaled.tabWidth == 150)
        #expect(scaled.contentWidth == 8 * 150)
        #expect(scaled.visibleWidth == 1000 - 32 - 8 - 64)
        // A frozen width (closing with the pointer) is clamped to the scaled minimum too.
        #expect(TabStripMetrics.layout(stripWidth: 1000, count: 2, frozenTabWidth: 120, minimumTabWidth: 150).tabWidth == 150)
        // The drag gap reserves one scaled tab width.
        let dragging = TabStripMetrics.layout(stripWidth: 1000, count: 8, reserveGapAt: 3, minimumTabWidth: 150)
        #expect(dragging.gap == .init(x: 3 * 150, width: 150))
    }

    @Test func insertionIndex() {
        #expect(TabStripMetrics.insertionIndex(forContentX: 250, count: 5, tabWidth: 100) == 2)
        #expect(TabStripMetrics.insertionIndex(forContentX: -10, count: 5, tabWidth: 100) == 0)
        #expect(TabStripMetrics.insertionIndex(forContentX: 9000, count: 5, tabWidth: 100) == 5)
        #expect(TabStripMetrics.insertionIndex(forContentX: 10, count: 5, tabWidth: 0) == 5)
    }

    @Test func emptyStrip() {
        let layout = TabStripMetrics.layout(stripWidth: 300, count: 0)
        #expect(layout.tabs.isEmpty && !layout.overflows && layout.contentWidth == 0)
    }
}

struct TabSelectionRulesTests {
    @Test func closingTheActiveTabActivatesTheRightNeighbour() {
        #expect(TabSelectionRules.nextSelection(afterRemoving: 2, count: 5, selected: 2) == 2)
        #expect(TabSelectionRules.nextSelection(afterRemoving: 0, count: 5, selected: 0) == 0)
    }

    @Test func closingTheLastActiveTabActivatesTheNewLastTab() {
        #expect(TabSelectionRules.nextSelection(afterRemoving: 4, count: 5, selected: 4) == 3)
        #expect(TabSelectionRules.nextSelection(afterRemoving: 1, count: 2, selected: 1) == 0)
    }

    @Test func closingAnInactiveTabKeepsTheActiveTab() {
        #expect(TabSelectionRules.nextSelection(afterRemoving: 1, count: 5, selected: 3) == 2, "left of the active tab: the index shifts")
        #expect(TabSelectionRules.nextSelection(afterRemoving: 4, count: 5, selected: 3) == 3)
    }

    @Test func noTabRemains() {
        #expect(TabSelectionRules.nextSelection(afterRemoving: 0, count: 1, selected: 0) == nil)
        #expect(TabSelectionRules.nextSelection(afterRemoving: 5, count: 3, selected: 0) == nil)
        #expect(TabSelectionRules.nextSelection(afterRemoving: 0, count: 3, selected: 7) == nil)
    }

    @Test func exhaustiveSingleCloses() {
        for count in 1...8 {
            for selected in 0..<count {
                for index in 0..<count {
                    let result = TabSelectionRules.nextSelection(afterRemoving: index, count: count, selected: selected)
                    if count == 1 { #expect(result == nil); continue }
                    let remaining = Array(0..<count).filter { $0 != index }
                    let expectedTab: Int = index == selected ? (index < count - 1 ? index + 1 : index - 1) : selected
                    #expect(result.map { remaining[$0] } == expectedTab, "count \(count) selected \(selected) close \(index)")
                }
            }
        }
    }

    @Test func closeOthersAndCloseToTheRight() {
        #expect(TabSelectionRules.indicesForCloseOthers(target: 2, count: 4) == [0, 1, 3])
        #expect(TabSelectionRules.nextSelection(afterRemoving: [0, 1, 3], count: 4, selected: 0, preferred: 2) == 0)
        #expect(TabSelectionRules.indicesForCloseToRight(target: 1, count: 4) == [2, 3])
        #expect(TabSelectionRules.indicesForCloseToRight(target: 3, count: 4).isEmpty)
        // The active tab was among the closed ones: the target becomes active.
        #expect(TabSelectionRules.nextSelection(afterRemoving: [2, 3], count: 4, selected: 3, preferred: 1) == 1)
        // Otherwise the active tab stays.
        #expect(TabSelectionRules.nextSelection(afterRemoving: [2, 3], count: 4, selected: 0, preferred: 1) == 0)
        #expect(TabSelectionRules.nextSelection(afterRemoving: [0, 1, 2], count: 3, selected: 1) == nil)
        #expect(TabSelectionRules.nextSelection(afterRemoving: [1, 2], count: 4, selected: 1) == 1, "the first survivor after the old index")
        #expect(TabSelectionRules.nextSelection(afterRemoving: [2, 3], count: 4, selected: 3) == 1, "else the last survivor before it")
    }

    @Test func moves() {
        #expect(TabSelectionRules.selectionAfterMove(from: 1, to: 3, count: 5, selected: 1) == 3)
        #expect(TabSelectionRules.selectionAfterMove(from: 0, to: 2, count: 5, selected: 1) == 0)
        #expect(TabSelectionRules.selectionAfterMove(from: 3, to: 0, count: 5, selected: 1) == 2)
        #expect(TabSelectionRules.selectionAfterMove(from: 3, to: 4, count: 5, selected: 1) == 1)
    }

    @Test func nextPreviousAndNumbers() {
        #expect(TabSelectionRules.adjacentIndex(from: 2, count: 3, forward: true) == 0)
        #expect(TabSelectionRules.adjacentIndex(from: 0, count: 3, forward: false) == 2)
        #expect(TabSelectionRules.adjacentIndex(from: 0, count: 1, forward: true) == nil)
        #expect(TabSelectionRules.index(forShortcutNumber: 1, count: 3, ninthSelectsLast: false) == 0)
        #expect(TabSelectionRules.index(forShortcutNumber: 4, count: 3, ninthSelectsLast: false) == nil)
        #expect(TabSelectionRules.index(forShortcutNumber: 9, count: 12, ninthSelectsLast: false) == 8)
        #expect(TabSelectionRules.index(forShortcutNumber: 9, count: 12, ninthSelectsLast: true) == 11)
        #expect(TabSelectionRules.index(forShortcutNumber: 9, count: 3, ninthSelectsLast: true) == 2)
        #expect(TabSelectionRules.index(forShortcutNumber: 0, count: 3, ninthSelectsLast: false) == nil)
    }
}

struct TabTitleDisambiguatorTests {
    typealias Input = TabTitleDisambiguator.Input

    private static func tab(_ name: String, _ ancestors: [String], identity: String? = nil, kind: Input.Kind = .folder,
                            mount: String? = nil, bsd: String? = nil) -> Input {
        Input(id: UUID(), displayName: name, identity: identity ?? (ancestors.reversed() + [name]).joined(separator: "/"),
              ancestorDisplayNames: ancestors, kind: kind, mountPointName: mount, bsdName: bsd)
    }

    private func suffixes(_ inputs: [Input], enabled: Bool = true, fullPath: Bool = false) -> [String?] {
        let result = TabTitleDisambiguator.suffixes(for: inputs, enabled: enabled, fullPathMode: fullPath)
        return inputs.map { result[$0.id] }
    }

    @Test func noCollision() {
        #expect(suffixes([Self.tab("src", ["A"]), Self.tab("docs", ["A"])]) == [nil, nil])
    }

    @Test func parentLevel() {
        #expect(suffixes([Self.tab("src", ["ProjectA", "dev"]), Self.tab("src", ["ProjectB", "dev"])]) == ["ProjectA", "ProjectB"])
    }

    @Test func grandparentLevel() {
        #expect(suffixes([Self.tab("src", ["x", "a"]), Self.tab("src", ["x", "b"])]) == ["a › x", "b › x"])
    }

    @Test func deeperLevel() {
        #expect(suffixes([Self.tab("src", ["x", "y", "a"]), Self.tab("src", ["x", "y", "b"])]) == ["a › … › x", "b › … › x"])
    }

    @Test func threeWayUsesOneLevelForTheGroup() {
        #expect(suffixes([Self.tab("src", ["x", "a"]), Self.tab("src", ["x", "b"]), Self.tab("src", ["z", "c"])]) == ["a › x", "b › x", "c › z"])
    }

    @Test func sameFolderNeverGetsASuffix() {
        let first = Self.tab("src", ["tmp"], identity: "/tmp/src")
        let second = Self.tab("src", ["private", "tmp"], identity: "/tmp/src")
        #expect(suffixes([first, second]) == [nil, nil])
        let other = Self.tab("src", ["ProjectB"])
        #expect(suffixes([first, second, other]) == ["tmp", "tmp", "ProjectB"])
    }

    @Test func caseAndNormalizationCollide() {
        #expect(suffixes([Self.tab("Src", ["A"]), Self.tab("src", ["B"])]) == ["A", "B"])
        #expect(suffixes([Self.tab("Gr\u{00FC}n", ["A"]), Self.tab("Gru\u{0308}n", ["B"])]) == ["A", "B"])
        #expect(suffixes([Self.tab("src", ["Project"]), Self.tab("src", ["project", "x"])]) == ["Project", "x › project"], "ancestor names compare folded")
    }

    @Test func volumesFallBackToMountPointBSDNameAndOrdinal() {
        let mount = [Self.tab("Untitled", [], identity: "v1", kind: .volumeRoot, mount: "Untitled", bsd: "disk4s1"),
                     Self.tab("Untitled", [], identity: "v2", kind: .volumeRoot, mount: "Untitled 1", bsd: "disk5s1")]
        #expect(suffixes(mount) == ["Untitled", "Untitled 1"])
        let bsd = [Self.tab("Untitled", [], identity: "v1", kind: .volumeRoot, mount: "Untitled", bsd: "disk4s1"),
                   Self.tab("Untitled", [], identity: "v2", kind: .volumeRoot, mount: "Untitled", bsd: "disk5s1")]
        #expect(suffixes(bsd) == ["disk4s1", "disk5s1"])
        let ordinal = [Self.tab("Untitled", [], identity: "v1", kind: .volumeRoot), Self.tab("Untitled", [], identity: "v2", kind: .volumeRoot)]
        #expect(suffixes(ordinal) == ["1", "2"])
    }

    @Test func virtualLocationsNeverGetASuffix() {
        #expect(suffixes([Self.tab("Home", [], identity: "a", kind: .virtual), Self.tab("Home", ["x"], identity: "b", kind: .virtual)]) == [nil, nil])
    }

    @Test func searchTabsAreDisambiguatedByTheirScope() {
        let a = Self.tab("q – Search Results in src", ["ProjectA"], identity: "search:q|A/src", kind: .search)
        let b = Self.tab("q – Search Results in src", ["ProjectB"], identity: "search:q|B/src", kind: .search)
        #expect(suffixes([a, b]) == ["ProjectA", "ProjectB"])
    }

    @Test func settingOffOrFullPathModeGiveNoSuffix() {
        let tabs = [Self.tab("src", ["A"]), Self.tab("src", ["B"])]
        #expect(suffixes(tabs, enabled: false) == [nil, nil])
        #expect(suffixes(tabs, fullPath: true) == [nil, nil])
    }

    @Test func closingTheOtherTabRemovesTheSuffix() {
        let first = Self.tab("src", ["A"])
        let second = Self.tab("src", ["B"])
        #expect(suffixes([first, second]) == ["A", "B"])
        #expect(suffixes([first]) == [nil])
    }

    @Test func formattedTitles() {
        for language in ["en", "de"] {
            LocalizationOverride.withLanguage(language) {
                #expect(TabTitleDisambiguator.title("src", suffix: "ProjectA") == "src — ProjectA")
                #expect(TabTitleDisambiguator.accessibilityTitle("src", suffix: "ProjectA") == "src, ProjectA")
                #expect(TabTitleDisambiguator.title("src", suffix: nil) == "src")
                #expect(TabTitleDisambiguator.accessibilityTitle("src", suffix: "") == "src")
            }
        }
        #expect(TabTitleDisambiguator.showsSuffix(atTextWidth: 120))
        #expect(!TabTitleDisambiguator.showsSuffix(atTextWidth: 80))
    }
}
