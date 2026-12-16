import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

/// VIEW-012, VIEWS-G241, A11Y-G066, A11Y-G083: layout metrics derived from the typography.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ThemeMetricsTests {
    @Test func detailsRowsAre24PointsNormalAnd20PointsCompactAt100Percent() {
        #expect(Metrics(scale: 1).detailsRowHeight() == 24)
        #expect(Metrics(scale: 1, isCompact: true).detailsRowHeight() == 20)
    }

    @Test func the13PointBodyHasA16PointLineHeight() {
        #expect(Typography().lineHeight(.body) == 16)
        #expect(Typography.lineHeight(of: NSFont.systemFont(ofSize: 11)) == 13)
    }

    @Test func perLayoutTextSizesAreMultipliedByTheScale() {
        let typography = Typography(scale: 1.5)
        #expect(typography.itemNameSize(for: .icons) == 18)
        #expect(typography.itemNameSize(for: .details) == 19.5)
        let custom = ["details": 16, "icons": 12]
        #expect(typography.itemNameSize(for: .details, textSizePerLayout: custom) == 24)
        #expect(Typography(scale: 1).itemNameSize(for: .details, textSizePerLayout: ["details": 40]) == 16)
        #expect(Metrics(scale: 1).detailsRowHeight(textSizePerLayout: ["details": 16]) > 24)
    }

    @Test func fontsComeFromTheSystemFont() {
        let font = Typography(scale: 1.25).font(.headline)
        #expect(font.pointSize == 16.25)
        #expect(font.familyName == NSFont.systemFont(ofSize: 13).familyName)
    }

    @Test func hitRectsGrowToTheMinimumTarget() {
        let glyph = CGRect(x: 10, y: 10, width: 16, height: 16)
        let hit = Metrics.hitRect(for: glyph)
        #expect(hit.width == 20 && hit.height == 20)
        #expect(hit.midX == glyph.midX && hit.midY == glyph.midY)
        #expect(Metrics.hitRect(for: CGRect(x: 0, y: 0, width: 30, height: 30)).width == 30)
        #expect(Metrics.minimumHitTarget == 20)
        #expect(Metrics.preferredHitTarget == 24)
    }

    @Test func compactViewShrinksGridSpacingAndUsesSmallSidebarRows() {
        #expect(Metrics(scale: 1).gridSpacing() == 12)
        #expect(Metrics(scale: 1, isCompact: true).gridSpacing() == 6)
        #expect(Metrics(scale: 1).gridSpacing(factor: 2) == 24)
        #expect(Metrics(scale: 1).gridSpacing(factor: 9) == 24)
        #expect(Metrics(scale: 1, isCompact: true).gridLabelPadding < Metrics(scale: 1).gridLabelPadding)
        #expect(Metrics(scale: 1, isCompact: true).navigationRowSizeStyle == .small)
        #expect(Metrics(scale: 1).navigationRowSizeStyle == .default)
    }

    @Test func contentRowsAreFiftySixPointsAtTheDefaultTextSize() {
        // VIEW-009: 16 + 2 × 13 + 2 × 7 = 56, but never shorter than the 48-pt icon plus padding.
        let metrics = Metrics(scale: 1)
        #expect(metrics.contentRowHeight(secondaryLines: 2) == CGFloat(62))
        #expect(metrics.contentRowHeight(secondaryLines: 4) > metrics.contentRowHeight(secondaryLines: 2))
    }

    @Test func layoutIconSizesFollowPlanSection5() {
        #expect(Metrics.iconSize(for: .extraLargeIcons) == 256)
        #expect(Metrics.iconSize(for: .largeIcons) == 96)
        #expect(Metrics.iconSize(for: .mediumIcons) == 48)
        #expect(Metrics.iconSize(for: .smallIcons) == 16)
        #expect(Metrics.iconSize(for: .tiles) == 48)
        #expect(Metrics.iconSize(for: .details) == 16)
    }

    @Test func tagDotsScaleWithTheNameFont() {
        #expect(Metrics.tagDotDiameter(forFontSize: 13) == 8)
        #expect(Metrics.tagDotDiameter(forFontSize: 26) > 8)
        #expect(Metrics.tagDotDiameter(forFontSize: 4) == 6)
    }
}

/// A11Y-G083, A11Y-G066: scalable layout metrics without clipping.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct LayoutMetricsTests {
    @Test(arguments: TextScale.steps)
    func detailsRowHeightFollowsTheFormulaAtEveryScale(scale: Double) {
        let metrics = Metrics(scale: scale)
        let size = Typography.bodySize * CGFloat(scale)
        let lineHeight = Typography.lineHeight(of: NSFont.systemFont(ofSize: size))
        #expect(metrics.detailsRowHeight(forFontSize: size) == (lineHeight * 1.25).rounded(.up) + 4)
        #expect(metrics.detailsRowHeight(forFontSize: size) >= Metrics.minimumHitTarget)
        #expect(Metrics(scale: scale, isCompact: true).detailsRowHeight(forFontSize: size) <= metrics.detailsRowHeight(forFontSize: size))
    }

    @Test func rowIconsAre16Then20Then32() {
        #expect(Metrics(scale: 1).detailsRowIconSize == 16)
        #expect(Metrics(scale: 1.25).detailsRowIconSize == 16)
        #expect(Metrics(scale: 1.5).detailsRowIconSize == 20)
        #expect(Metrics(scale: 1.75).detailsRowIconSize == 20)
        #expect(Metrics(scale: 2).detailsRowIconSize == 32)
        #expect(Metrics(scale: 2.25).detailsRowIconSize == 32)
    }

    @Test func chromeHeightsFollowTheFontWithoutClipping() {
        let normal = Metrics(scale: 1), large = Metrics(scale: 2.25)
        #expect(normal.tabHeight >= 28)
        #expect(large.tabHeight > normal.tabHeight)
        #expect(large.statusBarHeight > normal.statusBarHeight)
        #expect(large.commandBarHeight >= Typography(scale: 2.25).lineHeight(.body))
        #expect(large.navigationBarHeight > normal.navigationBarHeight)
        #expect(large.minimumTabWidth(base: 100) == 225)
    }

    @Test func iconLabelAreaIsTwoLinesOrThreeWithFullNames() {
        let metrics = Metrics(scale: 1)
        let line = Typography.lineHeight(of: Typography().itemNameFont(for: .icons))
        #expect(metrics.iconLabelHeight() == (line * 2).rounded(.up))
        #expect(metrics.iconLabelHeight(showsFullNames: true) == (line * 3).rounded(.up))
    }

    @Test func secondaryTextNeverRendersBelowTenPoints() {
        #expect(Typography(scale: 0.85).pointSize(.secondary) == 10)
        #expect(Typography(scale: 0.85).pointSize(.statusBar) == 10)
        #expect(Typography(scale: 0.85).pointSize(.caption) == 10)
        #expect(Typography(scale: 2).pointSize(.secondary) == 22)
        #expect(Typography(scale: 1).pointSize(.body) == 13)
    }
}

/// A11Y-G081, VIEWS-G241, D-66: the app-wide text scale.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct TextScaleTests {
    @Test func stepsAreTheBindingTableOfD66() {
        #expect(TextScale.steps == [0.85, 1.0, 1.25, 1.5, 1.75, 2.0, 2.25])
    }

    @Test func biggerStepsFrom100To125To150AndDefaultFollowsTheSystem() {
        let scale = TextScale(customFactor: 1.0)
        #expect(scale.increase() == 1.25)
        #expect(scale.factor == 1.25)
        #expect(scale.increase() == 1.5)
        #expect(!scale.followsSystem)
        scale.resetToDefault()
        #expect(scale.followsSystem)
        #expect(scale.customFactor == nil)
        #expect(scale.factor == 1)
    }

    @Test func biggerIsDisabledAtTheMaximumAndSmallerAtTheMinimum() {
        let largest = TextScale(customFactor: 2.25)
        #expect(!largest.canIncrease)
        #expect(largest.increase() == nil)
        #expect(largest.canDecrease)
        let smallest = TextScale(customFactor: 0.85)
        #expect(!smallest.canDecrease)
        #expect(smallest.decrease() == nil)
        #expect(smallest.customFactor == 0.85)
        #expect(smallest.canIncrease)
    }

    @Test func steppingStartsFromTheSystemScaleWhileFollowingIt() {
        let scale = TextScale(customFactor: nil, systemFactor: 1.15)
        #expect(scale.factor == 1.15)
        #expect(scale.increase() == 1.25)
        let other = TextScale(customFactor: nil, systemFactor: 1.15)
        #expect(other.decrease() == 1.0)
    }

    @Test func factorsAreClampedAndNonFiniteValuesIgnored() {
        #expect(TextScale(customFactor: 5).factor == 2.25)
        #expect(TextScale(customFactor: 0.2).factor == 0.85)
        #expect(TextScale(customFactor: .nan).customFactor == nil)
        #expect(TextScale(customFactor: nil, systemFactor: .infinity).factor == 1)
        #expect(TextScale.nearestStep(to: 1.3) == 1.25)
        #expect(TextScale.percent(1.25) == 125)
    }

    @Test func settingsApplyAccessibilityTextSize() {
        var settings = AppSettings()
        settings.accessibility.textSize = 1.75
        let scale = TextScale()
        scale.apply(settings: settings)
        #expect(scale.factor == 1.75)
        #expect(scale.typography.pointSize(.body) == 13 * 1.75)
    }

    @Test func typographyChangesAreObservable() async {
        let scale = TextScale(customFactor: 1)
        var observed: [Double] = []
        let tracker = ObservationTracker.track { observed.append(scale.factor) }
        scale.increase()
        await drainMainQueue()
        #expect(observed == [1, 1.25])
        tracker.invalidate()
    }
}
