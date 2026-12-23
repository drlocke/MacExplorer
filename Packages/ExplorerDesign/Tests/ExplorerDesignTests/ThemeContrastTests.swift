import AppKit
import Foundation
import Testing
@testable import ExplorerDesign

/// A11Y-G090, A11Y-G093, VIEW-146: colour tokens resolve per appearance and meet the WCAG
/// thresholds measured against `controlBackgroundColor`.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ContrastTokenTests {
    @Test func contrastMathMatchesTheWCAGReferenceValues() {
        let white = ContrastMath.RGBA(red: 1, green: 1, blue: 1)
        let black = ContrastMath.RGBA(red: 0, green: 0, blue: 0)
        #expect(abs(ContrastMath.contrastRatio(black, on: white) - 21) < 0.01)
        #expect(abs(ContrastMath.contrastRatio(white, on: white) - 1) < 0.001)
        // Black at α 0.65 on white is the high-contrast secondary text: 6.98 : 1 (A11Y-G093 a).
        let secondary = ContrastMath.RGBA(red: 0, green: 0, blue: 0, alpha: 0.65)
        #expect(abs(ContrastMath.contrastRatio(secondary, on: white) - 6.98) < 0.1)
        #expect(ContrastMath.minimumTextContrast(pointSize: 13, isBold: false) == 4.5)
        #expect(ContrastMath.minimumTextContrast(pointSize: 18, isBold: false) == 3)
        #expect(ContrastMath.minimumTextContrast(pointSize: 14, isBold: true) == 3)
    }

    @Test func hexColoursOfTheVIEW114TokensReachTheirMeasuredRatios() {
        let white = ContrastMath.RGBA(red: 1, green: 1, blue: 1)
        #expect(abs(ContrastMath.contrastRatio(.init(hex: 0x0040C0), on: white) - 8.42) < 0.1)
        #expect(abs(ContrastMath.contrastRatio(.init(hex: 0x1A7F37), on: white) - 5.08) < 0.1)
    }

    @Test(arguments: [Theme.AppearanceKind.light, .dark])
    func ghostedNamesReachTextContrast(kind: Theme.AppearanceKind) throws {
        let ratio = try #require(Theme.contrast(of: Theme.ghostedName, in: kind))
        #expect(ratio >= 4.5, "ghosted name \(ratio) in \(kind)")
    }

    @Test func ghostedNameIsLabelColorAtSeventyPercentOfItsAlpha() throws {
        let label = Theme.resolve(.labelColor, in: .light)
        let ghosted = Theme.resolve(Theme.ghostedName, in: .light)
        #expect(abs(ghosted.alphaComponent - label.alphaComponent * 0.7) < 0.01)
        // labelColor is 85 % black in light mode: 0.85 × 0.7 = 0.595.
        #expect(abs(ghosted.alphaComponent - 0.595) < 0.02)
    }

    @Test(arguments: [Theme.AppearanceKind.light, .dark])
    func highContrastSecondaryTextReachesTextContrast(kind: Theme.AppearanceKind) throws {
        let ratio = try #require(Theme.contrast(of: Theme.secondaryTextHighContrast, in: kind))
        #expect(ratio >= 4.5, "secondary high contrast \(ratio) in \(kind)")
    }

    @Test func compressedAndEncryptedNamesReachTextContrastInLightMode() throws {
        #expect(try #require(Theme.contrast(of: Theme.compressedName, in: .light)) >= 4.5)
        #expect(try #require(Theme.contrast(of: Theme.encryptedName, in: .light)) >= 4.5)
        for kind in Theme.AppearanceKind.allCases {
            #expect(try #require(Theme.contrast(of: Theme.comparisonDifferent, in: kind)) >= 4.5)
        }
        // Dark mode uses the system colours, which keep both states distinguishable.
        let darkBlue = Theme.resolve(Theme.compressedName, in: .dark)
        let systemBlue = Theme.resolve(.systemBlue, in: .dark)
        #expect(abs(darkBlue.blueComponent - systemBlue.blueComponent) < 0.01)
    }

    @Test(arguments: [Theme.AppearanceKind.light, .dark])
    func capacityTrackBorderReachesGraphicsContrast(kind: Theme.AppearanceKind) throws {
        let ratio = try #require(Theme.contrast(of: Theme.capacityTrackBorder, in: kind))
        #expect(ratio >= ContrastMath.minimumGraphicsContrast, "track border \(ratio) in \(kind)")
    }

    @Test func secondaryTextDefaultIsTheRecordedPlatformDeviation() throws {
        // secondaryLabelColor measures ≈ 3.95 : 1 on white (documented deviation); the
        // high-contrast token fixes it.
        let ratio = try #require(Theme.contrast(of: Theme.secondaryText, in: .light))
        #expect(ratio < 4.5)
        #expect(ratio > 3)
    }

    @Test func everyCustomTokenResolvesInEveryAppearance() {
        for (name, token) in Theme.customTokens {
            for kind in Theme.AppearanceKind.allCases {
                let resolved = Theme.resolve(token, in: kind)
                #expect(resolved.colorSpace == NSColorSpace.sRGB || resolved.type == .componentBased, "\(name) in \(kind)")
                #expect(resolved.alphaComponent > 0, "\(name) in \(kind)")
            }
        }
    }

}

/// A11Y-G090, VIEW-146: Increase Contrast mapping of the colour tokens.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ThemeContrastTests {
    @Test func separatorsSwitchToLabelColorWithIncreaseContrast() {
        let normal = Theme.value(.separator, in: .light)
        let high = Theme.value(.separator, in: .lightHighContrast)
        #expect(normal != high)
        #expect(abs(high.alphaComponent - 0.45) < 0.01)
        let label = Theme.resolve(.labelColor, in: .light)
        #expect(abs(high.redComponent - label.redComponent) < 0.01)
        // Surfaces that learn about Increase Contrast from the environment pick the token.
        #expect(Theme.Palette(increasesContrast: true).separator == Theme.separatorHighContrast)
        #expect(Theme.Palette().separator == Theme.separator)
        #expect(abs(Theme.resolve(Theme.separatorHighContrast, in: .light).alphaComponent - 0.45) < 0.01)
    }

    @Test func tokensResolveDistinctValuesForHighContrastAppearances() {
        // The Increase Contrast appearances cannot be instantiated without the system setting;
        // the token values of those kinds are checked directly (Open issue 6: measured on a
        // machine with the setting on before release).
        #expect(Theme.value(.dropTargetFill, in: .light).alphaComponent != Theme.value(.dropTargetFill, in: .lightHighContrast).alphaComponent)
        #expect(Theme.value(.buttonBorder, in: .dark).alphaComponent != Theme.value(.buttonBorder, in: .darkHighContrast).alphaComponent)
        #expect(Theme.value(.separator, in: .dark) != Theme.value(.separator, in: .darkHighContrast))
    }

    @Test func appearanceKindsMapAppKitAppearances() throws {
        let dark = try #require(NSAppearance(named: .darkAqua))
        #expect(Theme.AppearanceKind(dark) == .dark)
        // Without the system setting AppKit hands out the plain appearance for the Increase
        // Contrast names; it must still map to the right brightness.
        let highContrastDark = try #require(NSAppearance(named: .accessibilityHighContrastDarkAqua))
        #expect(Theme.AppearanceKind(highContrastDark).isDark)
        #expect(Theme.AppearanceKind.darkHighContrast.appearanceName == .accessibilityHighContrastDarkAqua)
        #expect(Theme.AppearanceKind.darkHighContrast.isDark)
        #expect(Theme.AppearanceKind.lightHighContrast.isHighContrast)
    }

    @Test func paletteChoosesSecondaryTextAndBorders() {
        let plain = Theme.Palette()
        #expect(plain.secondaryText == Theme.secondaryText)
        #expect(!plain.drawsSelectionBorder)
        #expect(plain.drawsCapacityTrackBorder(in: .light))
        #expect(!plain.drawsCapacityTrackBorder(in: .dark))
        let contrast = Theme.Palette(increasesTextContrast: true, increasesContrast: true)
        #expect(contrast.secondaryText == Theme.secondaryTextHighContrast)
        #expect(contrast.drawsSelectionBorder && contrast.drawsHoverBorder)
        #expect(contrast.drawsCapacityTrackBorder(in: .dark))
    }
}
