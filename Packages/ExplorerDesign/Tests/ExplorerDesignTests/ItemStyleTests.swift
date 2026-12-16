import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

/// VIEW-140, VIEW-141, VIEW-142, VIEW-146, VIEW-114, A11Y-G092, A11Y-G093: item drawing rules.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ItemStyleTests {
    @Test func hiddenAndCutItemsGhostTheIconAtHalfOpacity() {
        #expect(ItemStyle(state: .init(isHidden: true)).iconAlpha == 0.5)
        #expect(ItemStyle(state: .init(isCut: true)).iconAlpha == 0.5)
        #expect(ItemStyle(state: .init()).iconAlpha == 1)
    }

    @Test func increaseContrastGhostsAtSixtyPercentWithTheEyeSlashBadge() {
        let environment = ItemStyle.Environment(increasesContrast: true, showsNonColorBadges: true)
        let style = ItemStyle(state: .init(isHidden: true), environment: environment)
        #expect(style.iconAlpha == 0.6)
        #expect(style.miniBadges == [.hidden])
        #expect(ItemStyle.MiniBadge.hidden.symbolName == "eye.slash")
    }

    @Test func ghostedNamesUseTheContrastSafeToken() {
        #expect(ItemStyle(state: .init(isHidden: true)).nameColor == Theme.ghostedName)
        #expect(ItemStyle(state: .init(isCut: true)).secondaryTextColor == Theme.ghostedName)
        #expect(ItemStyle(state: .init()).nameColor == Theme.primaryText)
    }

    @Test func itemStateComesFromTheItemFlags() {
        let hidden = TestItems.file(".profile")
        #expect(ItemVisualState(item: hidden, isCut: false).isHidden)
        #expect(!ItemVisualState(item: hidden, isCut: false, showsHiddenItems: false).isHidden)
        let flagged = TestItems.file("a.txt", flags: [.hidden, .compressed])
        let state = ItemVisualState(item: flagged, isCut: true)
        #expect(state.isHidden && state.isCompressed && state.isCut && state.isGhosted)
    }

    @Test func selectionIsAccentWhenEmphasizedAndGrayOtherwise() {
        let active = ItemStyle(state: .init(isSelected: true, isEmphasized: true))
        #expect(active.selectionFill == NSColor.selectedContentBackgroundColor)
        #expect(active.nameColor == NSColor.alternateSelectedControlTextColor)
        let inactive = ItemStyle(state: .init(isSelected: true, isEmphasized: false))
        #expect(inactive.selectionFill == NSColor.unemphasizedSelectedContentBackgroundColor)
        #expect(inactive.nameColor == Theme.primaryText)
        #expect(ItemStyle(state: .init()).selectionFill == nil)
    }

    @Test func iconLayoutsKeepTheLabelColourOnTheirPill() {
        let icon = ItemStyle(state: .init(isSelected: true, isEmphasized: true), shape: .icon)
        #expect(icon.nameColor == Theme.primaryText)
    }

    @Test func increaseContrastAddsASelectionBorder() {
        let style = ItemStyle(state: .init(isSelected: true), environment: .init(increasesContrast: true))
        #expect(style.selectionBorderWidth == 1)
        #expect(ItemStyle(state: .init(isSelected: true)).selectionBorderWidth == 0)
    }

    @Test func hoverIsASubtleFillOnlyForUnselectedItems() {
        #expect(ItemStyle(state: .init(isHovered: true)).hoverFill == Theme.hoverFill)
        #expect(ItemStyle(state: .init(isSelected: true, isHovered: true)).hoverFill == nil)
        #expect(ItemStyle(state: .init(isHovered: true), environment: .init(highlightsOnHover: false)).hoverFill == nil)
        #expect(ItemStyle(state: .init(isHovered: true), environment: .init(increasesContrast: true)).hoverBorderWidth == 1)
    }

    @Test func compressedAndEncryptedNamesAreColouredOnlyWithTheSetting() {
        let compressed = ItemVisualState(isCompressed: true)
        #expect(ItemStyle(state: compressed).nameColor == Theme.primaryText)
        let on = ItemStyle.Environment(colorsCompressedAndEncrypted: true)
        #expect(ItemStyle(state: compressed, environment: on).nameColor == Theme.compressedName)
        #expect(ItemStyle(state: .init(isEncrypted: true), environment: on).nameColor == Theme.encryptedName)
        LocalizationOverride.withLanguage("en") {
            #expect(ItemStyle(state: compressed, environment: on).accessibilityStates == ["compressed"])
        }
        #expect(ItemStyle(state: compressed).accessibilityStates.isEmpty)
    }

    @Test func differentiateWithoutColorShowsScissorsForCutAndBadgesForColouredNames() {
        let environment = ItemStyle.Environment(showsNonColorBadges: true, colorsCompressedAndEncrypted: true)
        let style = ItemStyle(state: .init(isCut: true, isCompressed: true, isEncrypted: true), environment: environment)
        #expect(style.miniBadges == [.cut, .encrypted, .compressed])
        #expect(ItemStyle.MiniBadge.cut.symbolName == "scissors")
        #expect(ItemStyle.MiniBadge.compressed.symbolName == "archivebox")
        #expect(ItemStyle(state: .init(isCut: true)).miniBadges.isEmpty)
    }

    @Test func reduceHighlightingEffectsRemovesTheDropTargetGlow() {
        #expect(ItemStyle(state: .init(isDropTarget: true)).dropTargetFill != nil)
        let reduced = ItemStyle(state: .init(isDropTarget: true), environment: .init(reducesHighlightingEffects: true))
        #expect(reduced.dropTargetFill == nil)
        #expect(reduced.drawsDropTargetBorder)
    }

    @Test func highlightShapesFollowTheLayoutFamily() {
        let bounds = CGRect(x: 0, y: 0, width: 120, height: 140)
        let icon = CGRect(x: 12, y: 40, width: 96, height: 96), label = CGRect(x: 10, y: 4, width: 100, height: 30)
        #expect(ItemStyle(state: .init(), shape: .row).highlightPaths(bounds: bounds, iconRect: icon, labelRect: label).count == 1)
        let iconPaths = ItemStyle(state: .init(), shape: .icon).highlightPaths(bounds: bounds, iconRect: icon, labelRect: label)
        #expect(iconPaths.count == 2)
        #expect(iconPaths[0].bounds.contains(icon))
        #expect(iconPaths[1].bounds.contains(label))
        #expect(ItemStyle(state: .init(), shape: .tile).highlightPaths(bounds: bounds, iconRect: icon, labelRect: label).count == 1)
    }

    @Test func drawingIntoABitmapWorks() throws {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4,
                                                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        ItemStyle(state: .init(isSelected: true, isEmphasized: true, isDropTarget: true), environment: .init(increasesContrast: true))
            .drawBackground(bounds: CGRect(x: 0, y: 0, width: 64, height: 64), iconRect: .zero, labelRect: .zero)
        NSGraphicsContext.restoreGraphicsState()
        #expect((rep.colorAt(x: 32, y: 32)?.alphaComponent ?? 0) > 0)
    }
}
