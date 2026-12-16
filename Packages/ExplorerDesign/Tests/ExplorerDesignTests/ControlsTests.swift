import AppKit
import ExplorerCore
import ExplorerPreview
import Foundation
import Testing
@testable import ExplorerDesign

/// VIEW-210, A11Y-G092: tag dots.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct TagDotsViewTests {
    @Test func twoTagsShowTwoDotsAndFourTagsShowThree() {
        let view = TagDotsView()
        view.tags = [FinderTag(name: "Red", color: .red), FinderTag(name: "Green", color: .green)]
        #expect(view.colors == [.red, .green])
        #expect(!view.isHidden)
        view.tags = [FinderTag(name: "A", color: .red), FinderTag(name: "B", color: .green), FinderTag(name: "C", color: .blue), FinderTag(name: "D", color: .orange)]
        #expect(view.colors.count == 3)
        #expect(view.intrinsicContentSize.width == TagDotsLayout.size(dotCount: 3, diameter: 8).width)
    }

    @Test func colourlessTagsHideTheView() {
        let view = TagDotsView()
        view.tags = [FinderTag(name: "Work")]
        #expect(view.colors.isEmpty)
        #expect(view.isHidden)
    }

    @Test func dotsCarryTheTagNamesForVoiceOverAndTheTooltip() {
        let view = TagDotsView()
        LocalizationOverride.withLanguage("en") {
            view.tags = [FinderTag(name: "Red", color: .red), FinderTag(name: "Work", color: .none)]
            #expect(view.accessibilityLabel() == "Tags: Red, Work")
            #expect(view.toolTip == "Tags: Red, Work")
        }
        #expect(view.accessibilityRole() == .image)
    }

    @Test func differentiateWithoutColorGivesEveryColourItsOwnShape() {
        let colors: [TagColor] = [.red, .orange, .yellow, .green, .blue, .purple, .gray]
        let shapes = colors.map(TagDotShape.init)
        #expect(Set(shapes).count == 7)
        let view = TagDotsView()
        #expect(view.shape(for: .blue) == .circle)
        view.differentiatesWithoutColor = true
        #expect(view.shape(for: .blue) == .hexagon)
        for shape in TagDotShape.allCases {
            #expect(!shape.path(in: CGRect(x: 0, y: 0, width: 10, height: 10)).isEmpty)
        }
    }

    @Test func drawingDoesNotFail() throws {
        let view = TagDotsView(frame: NSRect(x: 0, y: 0, width: 30, height: 10))
        view.tags = [FinderTag(name: "Red", color: .red)]
        view.differentiatesWithoutColor = true
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        #expect(rep.pixelsWide > 0)
    }
}

/// DEV-002, A11Y-G092, A11Y-G093: the capacity bar.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct CapacityBarTests {
    static let gib: Int64 = 1 << 30

    @Test func textUsesBinaryAdaptiveUnitsAndSwitchesToDecimal() {
        LocalizationOverride.withLanguage("en") {
            let binary = CapacityBarModel(freeBytes: 123 * Self.gib, totalBytes: 465 * Self.gib, locale: Locale(identifier: "en_US"))
            #expect(binary.text == "123 GB free of 465 GB")
            let decimal = CapacityBarModel(freeBytes: 123_000_000_000, totalBytes: 465_000_000_000, sizeUnits: .decimal, locale: Locale(identifier: "en_US"))
            #expect(decimal.text.contains("123"))
            #expect(decimal.text.contains("465"))
        }
        LocalizationOverride.withLanguage("de") {
            let model = CapacityBarModel(freeBytes: 123 * Self.gib, totalBytes: 465 * Self.gib, locale: Locale(identifier: "de_DE"))
            #expect(model.text == "123 GB frei von 465 GB")
        }
    }

    @Test func barTurnsRedBelowTenPercentFree() {
        let low = CapacityBarModel(freeBytes: 99, totalBytes: 1000)
        let edge = CapacityBarModel(freeBytes: 100, totalBytes: 1000)
        #expect(low.isLowOnSpace)
        #expect(!edge.isLowOnSpace)
        let view = CapacityBarView()
        view.model = low
        #expect(view.fillColor == NSColor.systemRed)
        view.model = edge
        #expect(view.fillColor == NSColor.controlAccentColor)
    }

    @Test func lowSpaceIsSignalledByTextToo() {
        LocalizationOverride.withLanguage("en") {
            #expect(CapacityBarModel(freeBytes: 5, totalBytes: 1000).warningText == "Low disk space")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CapacityBarModel(freeBytes: 5, totalBytes: 1000).warningText == "Wenig Speicherplatz")
        }
        #expect(CapacityBarModel(freeBytes: 500, totalBytes: 1000).warningText == nil)
    }

    @Test func tooltipAddsTheStrictlyAvailableAndPurgeableSpace() {
        LocalizationOverride.withLanguage("en") {
            let model = CapacityBarModel(freeBytes: 100 * Self.gib, totalBytes: 500 * Self.gib, strictlyAvailableBytes: 88 * Self.gib,
                                         purgeableBytes: 12 * Self.gib, locale: Locale(identifier: "en_US"))
            let lines = model.toolTip.components(separatedBy: "\n")
            #expect(lines.count == 3)
            #expect(lines[1] == "88.0 GB available right now")
            #expect(lines[2] == "12.0 GB purgeable")
        }
        LocalizationOverride.withLanguage("de") {
            let model = CapacityBarModel(freeBytes: 100 * Self.gib, totalBytes: 500 * Self.gib, purgeableBytes: 12 * Self.gib,
                                         locale: Locale(identifier: "de_DE"))
            #expect(model.toolTip.hasSuffix("12,0 GB löschbar"))
        }
    }

    @Test func theBarIsALevelIndicatorWithAPercentValue() {
        let model = CapacityBarModel(freeBytes: 27, totalBytes: 100)
        #expect(model.usedPercent == 73)
        LocalizationOverride.withLanguage("en") { #expect(model.accessibilityValue == "73 percent used") }
        LocalizationOverride.withLanguage("de") { #expect(model.accessibilityValue == "73 Prozent belegt") }
        let view = CapacityBarView()
        LocalizationOverride.withLanguage("en") { view.model = model }
        #expect(view.accessibilityRole() == .levelIndicator)
        #expect(view.accessibilityValue() as? String == "73 percent used")
    }

    @Test func volumesWithoutCapacityShowNoBar() {
        let model = CapacityBarModel(freeBytes: 5 * Self.gib, totalBytes: 0)
        #expect(!model.hasCapacity)
        #expect(!model.isLowOnSpace)
        #expect(model.usedFraction == 0)
        let view = CapacityBarView()
        view.model = model
        #expect(view.isHidden)
    }

    @Test func theTrackBorderIsDrawnInLightModeAndWithIncreaseContrast() throws {
        let view = CapacityBarView(frame: NSRect(x: 0, y: 0, width: 100, height: 6))
        view.appearance = NSAppearance(named: .aqua)
        #expect(view.drawsTrackBorder)
        view.appearance = NSAppearance(named: .darkAqua)
        #expect(!view.drawsTrackBorder)
        view.increasesContrast = true
        #expect(view.drawsTrackBorder)
        view.model = CapacityBarModel(freeBytes: 10, totalBytes: 100)
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        #expect(rep.pixelsWide > 0)
    }
}

/// Shared controls: empty states, progress ring, menu buttons and check boxes.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ControlsTests {
    @Test func emptyStateShowsTitleSpinnerAndButtons() throws {
        var cleared = 0
        let view = EmptyStateView(content: .init(title: "No items match your search.", showsProgress: true,
                                                 actions: [.init(title: "Clear All Filters") { cleared += 1 }]))
        #expect(view.titleLabel.stringValue == "No items match your search.")
        #expect(view.progressIndicator != nil)
        #expect(view.buttons.count == 1)
        try #require(view.buttons.first).performClick(nil)
        #expect(cleared == 1)
        #expect(view.accessibilityRole() == .staticText)
        #expect(view.accessibilityLabel() == "No items match your search.")
        view.content = .init(title: "This folder is empty.")
        #expect(view.buttons.isEmpty && view.progressIndicator == nil)
    }

    @Test func anUnavailableEmptyStateActionKeepsItsButtonDimmed() throws {
        var pressed = 0
        let view = EmptyStateView(content: .init(title: "You don’t currently have permission to access this folder.", actions: [
            .init(title: "Open as Administrator (Read-Only)", isEnabled: false) { pressed += 1 }, .init(title: "Get Access Permanently…") { pressed += 10 },
        ]))
        #expect(view.buttons.map(\.isEnabled) == [false, true])
        #expect(view.buttons.map(\.title) == ["Open as Administrator (Read-Only)", "Get Access Permanently…"])
        // The dimmed button stays a child of the state for VoiceOver.
        #expect((view.accessibilityChildren() ?? []).count == 2)
        try #require(view.buttons.last).performClick(nil)
        #expect(pressed == 10)
    }

    @MainActor @Test func stackedEmptyStateButtonsShareTheWidestWidth() throws {
        let view = EmptyStateView(content: .init(title: "No items match your search.", actions: [
            .init(title: "Search Again on This Mac") {}, .init(title: "Search the Web") {}, .init(title: "Include System Files") {},
        ]))
        view.frame = NSRect(x: 0, y: 0, width: 520, height: 300)
        view.layoutSubtreeIfNeeded()
        let widths = view.buttons.map(\.frame.width)
        #expect(widths.count == 3)
        #expect(Set(widths).count == 1)
        let widest = view.buttons.map(\.intrinsicContentSize.width).max() ?? 0
        #expect((widths.first ?? 0) >= widest - 0.5)
    }

    @Test func emptyStateFollowsTheTypographyAndPalette() {
        let view = EmptyStateView(content: .init(title: "Empty", message: "Details"))
        view.typography = Typography(scale: 2)
        #expect(view.titleLabel.font?.pointSize == 26)
        view.palette = Theme.Palette(increasesTextContrast: true)
        #expect(view.titleLabel.textColor == Theme.secondaryTextHighContrast)
    }

    @Test func progressRingReportsPercentAndStopsRotatingWithReduceMotion() {
        let ring = ProgressRing(frame: NSRect(x: 0, y: 0, width: 16, height: 16))
        ring.fraction = 0.45
        LocalizationOverride.withLanguage("en") {
            ring.fraction = 0.45001
            #expect(ring.accessibilityValueText == "45 percent")
        }
        LocalizationOverride.withLanguage("de") { #expect(ring.accessibilityValueText == "45 Prozent") }
        #expect(!ring.isRotating)
        ring.fraction = nil
        #expect(ring.isRotating)
        ring.reducesMotion = true
        #expect(!ring.isRotating)
        LocalizationOverride.withLanguage("en") { #expect(ring.accessibilityValueText == "In progress") }
        #expect(ring.accessibilityRole() == .progressIndicator)
    }

    @Test func checkBoxesFollowTheVisibilityRuleAndLabels() {
        #expect(CheckboxOverlay.isVisible(isHovered: true, isSelected: false, selectionIsEmpty: true))
        #expect(CheckboxOverlay.isVisible(isHovered: false, isSelected: true, selectionIsEmpty: false))
        #expect(CheckboxOverlay.isVisible(isHovered: false, isSelected: false, selectionIsEmpty: false))
        #expect(!CheckboxOverlay.isVisible(isHovered: false, isSelected: false, selectionIsEmpty: true))
        #expect(CheckboxOverlay.selectAllState(selected: 0, total: 5) == .off)
        #expect(CheckboxOverlay.selectAllState(selected: 2, total: 5) == .mixed)
        #expect(CheckboxOverlay.selectAllState(selected: 5, total: 5) == .on)
        LocalizationOverride.withLanguage("en") {
            #expect(CheckboxOverlay(kind: .item).accessibilityLabel() == "Select item")
            #expect(CheckboxOverlay(kind: .selectAll).accessibilityLabel() == "Select all")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(CheckboxOverlay(kind: .item).accessibilityLabel() == "Objekt auswählen")
            #expect(CheckboxOverlay(kind: .selectAll).accessibilityLabel() == "Alle auswählen")
        }
        let box = CheckboxOverlay(kind: .selectAll)
        box.check = .mixed
        #expect(box.check == .mixed)
        #expect(box.intrinsicContentSize.width >= Metrics.minimumHitTarget)
    }
}
