import AppKit
import ExplorerCore
import Foundation

/// The semantic colour tokens of MacExplorer (VIEW-146, A11Y-G090, A11Y-G093).
///
/// Views use system colours or these tokens only; the Finder tag palette (`TagColor.systemColor`)
/// is the one set of fixed hues. Every token is a dynamic `NSColor` that resolves per
/// appearance — light, dark and the two Increase Contrast appearances — so appearance, accent
/// colour and contrast changes apply live without rebuilding views. Tokens that also depend on a
/// MacExplorer setting (`accessibility.increaseTextContrast`) are chosen through ``Palette``.
///
/// Contrast rules (A11Y-G093, verified by `ContrastTokenTests` against `controlBackgroundColor`):
/// - secondary text is `secondaryLabelColor` (Finder parity; 3.95 : 1 in light mode is a
///   recorded platform deviation) or, with increased text contrast, black/white at α 0.65;
/// - ghosted (cut or hidden) names use `labelColor` at 70 % of its own alpha (0.85 × 0.7 =
///   0.595), ≥ 4.5 : 1 in both modes, while the icon carries the 50 % ghosting;
/// - compressed and encrypted names (VIEW-114) use darker light-mode hues (#0040C0, #1A7F37);
/// - the capacity bar track has a border that reaches 3 : 1.
public nonisolated enum Theme {
    /// The four appearances tokens resolve for.
    public enum AppearanceKind: String, Hashable, Sendable, CaseIterable {
        /// Aqua.
        case light
        /// Dark Aqua.
        case dark
        /// Aqua with Increase Contrast.
        case lightHighContrast
        /// Dark Aqua with Increase Contrast.
        case darkHighContrast

        /// Whether the appearance is dark.
        public var isDark: Bool { self == .dark || self == .darkHighContrast }
        /// Whether the appearance is one of the Increase Contrast appearances.
        public var isHighContrast: Bool { self == .lightHighContrast || self == .darkHighContrast }

        /// The AppKit appearance name.
        public var appearanceName: NSAppearance.Name {
            switch self {
            case .light: .aqua
            case .dark: .darkAqua
            case .lightHighContrast: .accessibilityHighContrastAqua
            case .darkHighContrast: .accessibilityHighContrastDarkAqua
            }
        }

        /// The kind of an AppKit appearance.
        public init(_ appearance: NSAppearance) {
            switch appearance.bestMatch(from: [.accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua, .aqua, .darkAqua]) {
            case .darkAqua?: self = .dark
            case .accessibilityHighContrastAqua?: self = .lightHighContrast
            case .accessibilityHighContrastDarkAqua?: self = .darkHighContrast
            default: self = .light
            }
        }
    }

    // MARK: Tokens

    /// Primary item text (`labelColor`).
    public static let primaryText = NSColor.labelColor

    /// Secondary text at the default contrast: Date, Type and Size columns, status bar (A11Y-G093 a).
    public static let secondaryText = NSColor.secondaryLabelColor

    /// Secondary text with increased text contrast: black or white at α 0.65 (6.98 : 1 on white).
    public static let secondaryTextHighContrast = dynamic(.secondaryTextHighContrast)

    /// The name of a ghosted (cut or hidden) item: `labelColor` at 70 % of its alpha (A11Y-G093 b).
    public static let ghostedName = dynamic(.ghostedName)

    /// The factor applied to `labelColor`'s alpha for ghosted names.
    public static let ghostedNameAlphaFactor: CGFloat = 0.7

    /// Names of transparently compressed items with "Show compressed or encrypted files in
    /// colour" (VIEW-114): #0040C0 in light mode (8.42 : 1), `systemBlue` in dark mode.
    public static let compressedName = dynamic(.compressedName)

    /// Names of encrypted items (VIEW-114): #1A7F37 in light mode (5.08 : 1), `systemGreen` in dark mode.
    public static let encryptedName = dynamic(.encryptedName)

    /// Separators and grid lines: `separatorColor`, or `labelColor` at 45 % with Increase
    /// Contrast (A11Y-G090).
    public static let separator = dynamic(.separator)

    /// Separators with Increase Contrast, for surfaces whose appearance is not an Increase
    /// Contrast appearance (chosen by ``Palette/separator``).
    public static let separatorHighContrast = dynamic(.separatorHighContrast)

    /// The hover highlight of rows and items: `quaternaryLabelColor` at 50 % (VIEW-143).
    public static let hoverFill = dynamic(.hoverFill)

    /// The border of hover highlights with Increase Contrast (A11Y-G090).
    public static let hoverBorder = dynamic(.hoverBorder)

    /// The hover highlight of borderless bar buttons (command bar, address bar, status bar): about
    /// twice the row hover, so it reads on the bar's background like the system's toolbar buttons.
    public static let buttonHoverFill = dynamic(.buttonHoverFill)

    /// A borderless bar button while it is pressed or its menu is open.
    public static let buttonPressedFill = dynamic(.buttonPressedFill)

    /// The emphasized selection (view is first responder in the key window, VIEW-142).
    public static let selectionFill = NSColor.selectedContentBackgroundColor

    /// The unemphasized (gray) selection.
    public static let unemphasizedSelectionFill = NSColor.unemphasizedSelectedContentBackgroundColor

    /// The 1-pt selection border with Increase Contrast (VIEW-142, A11Y-G090).
    public static let selectionBorder = NSColor.labelColor

    /// Text on the emphasized selection.
    public static let selectedText = NSColor.alternateSelectedControlTextColor

    /// The 2-pt outline added to custom focus rings with Increase Contrast (A11Y-G048).
    public static let focusOutline = NSColor.labelColor

    /// The system focus ring colour.
    public static let focusRing = NSColor.keyboardFocusIndicatorColor

    /// The fill of the capacity bar (DEV-002): the accent colour.
    public static let capacityFill = NSColor.controlAccentColor

    /// The fill of the capacity bar below 10 % free space.
    public static let capacityFillLow = NSColor.systemRed

    /// The capacity bar track.
    public static let capacityTrack = NSColor.quaternaryLabelColor

    /// The capacity bar track border (A11Y-G093 d): drawn in light mode and with Increase
    /// Contrast; black/white at α 0.5 so it reaches 3 : 1 against the tile background.
    public static let capacityTrackBorder = dynamic(.capacityTrackBorder)

    /// Mini-badges that replace colour-only signals are never tinted (A11Y-G092).
    public static let badgeGlyph = NSColor.labelColor

    /// Low-disk-space warnings and progress errors (glyph + text, A11Y-G092).
    public static let warning = NSColor.systemRed

    /// The drop-target highlight fill (VIEW-145).
    public static let dropTargetFill = dynamic(.dropTargetFill)

    /// The drop-target border.
    public static let dropTargetBorder = NSColor.selectedContentBackgroundColor

    /// Opaque surface of glass chrome with Reduce Transparency (A11Y-G091).
    public static let opaqueChrome = NSColor.windowBackgroundColor

    /// Opaque surface of HUDs, infotips and popover-like panels with Reduce Transparency.
    public static let opaqueHUD = NSColor.controlBackgroundColor

    /// The background secondary text is measured against (A11Y-G093).
    public static let contentBackground = NSColor.controlBackgroundColor

    /// The 1-pt border of icon-only buttons with Show Borders (A11Y-G091).
    public static let buttonBorder = dynamic(.buttonBorder)

    /// The fill of the active tab and of pressed chrome buttons (TAB-012): a veil that differs
    /// from the chrome in both appearances (the macOS 26/27 chrome is white in light mode and
    /// near black in dark mode, so a white "raised" fill would be invisible), stronger with
    /// Increase Contrast.
    public static let tabSelectedFill = dynamic(.tabSelectedFill)

    /// The fill of a hovered inactive tab (TAB-012).
    public static let tabHoverFill = dynamic(.tabHoverFill)

    /// The border of tabs with Increase Contrast (TAB-076): `labelColor` at 45 %.
    public static let tabBorder = dynamic(.tabBorder)

    /// Names, dates and symbols of items that differ in a comparison (CMP-003).
    public static let comparisonDifferent = dynamic(.comparisonDifferent)

    /// Names and symbols of items on one side of a comparison only: the accent colour, readable as text.
    public static let comparisonOneSided = dynamic(.comparisonOneSided)

    /// The symbol of a server's reachability; its shape says the same without the color (SRV-008).
    public static func reachability(_ reachability: ServerReachability) -> NSColor {
        switch reachability {
        case .reachable: encryptedName
        case .noService, .notReachable: comparisonDifferent
        case .checking, .unknown: .secondaryLabelColor
        }
    }

    /// The row of a changed line.
    public static let comparisonDifferentFill = dynamic(.comparisonDifferentFill)

    /// The changed part of a line.
    public static let comparisonInlineFill = dynamic(.comparisonInlineFill)

    /// The row of a line on one side only.
    public static let comparisonOneSidedFill = dynamic(.comparisonOneSidedFill)

    /// The place without a counterpart.
    public static let comparisonGapFill = dynamic(.comparisonGapFill)

    /// The plate of the video duration badge on thumbnails (VIEW-152), the same in every appearance.
    public static let mediaBadgeBackground = NSColor(white: 0, alpha: 0.65)

    /// The text of the video duration badge.
    public static let mediaBadgeText = NSColor.white

    /// The play and cloud glyphs drawn over Gallery thumbnails (on their dark shadow), the same
    /// in every appearance.
    public static let mediaGlyph = NSColor.white

    /// The veil over a hovered Gallery thumbnail.
    public static let mediaHoverVeil = NSColor(white: 1, alpha: 0.14)

    /// The item info line under icon names (VIEWS-G242): the Windows blue, as the system blue
    /// of the appearance (brighter in Dark Mode and with Increase Contrast).
    public static let itemInfoText = NSColor.systemBlue

    /// The background of a search hit in a name (SRCH-024): the system find highlight, the same
    /// yellow in both appearances.
    public static let hitHighlightFill = NSColor.findHighlightColor

    /// The text of a search hit on ``hitHighlightFill``: black in both appearances, which keeps
    /// 4.5:1 contrast on the find highlight.
    public static let hitHighlightText = NSColor.black

    /// Every custom token by name (tests resolve all of them in every appearance).
    public static var customTokens: [String: NSColor] {
        Dictionary(uniqueKeysWithValues: Token.allCases.map { ($0.rawValue, dynamic($0)) })
    }

    // MARK: Custom tokens

    /// The custom tokens: dynamic colours computed per appearance kind by ``value(_:in:)``.
    public enum Token: String, Hashable, Sendable, CaseIterable {
        /// Secondary text with increased text contrast.
        case secondaryTextHighContrast
        /// Names of cut and hidden items.
        case ghostedName
        /// Names of compressed items (VIEW-114).
        case compressedName
        /// Names of encrypted items (VIEW-114).
        case encryptedName
        /// Separators and grid lines.
        case separator
        /// Separators with Increase Contrast in any appearance (`labelColor` at 45 %).
        case separatorHighContrast
        /// The hover highlight.
        case hoverFill
        /// The hover border with Increase Contrast.
        case hoverBorder
        /// The hover highlight of borderless bar buttons.
        case buttonHoverFill
        /// A pressed borderless bar button.
        case buttonPressedFill
        /// The capacity bar track border.
        case capacityTrackBorder
        /// The drop-target highlight fill.
        case dropTargetFill
        /// Icon-only button borders with Show Borders.
        case buttonBorder
        /// The active tab (TAB-012).
        case tabSelectedFill
        /// A hovered inactive tab.
        case tabHoverFill
        /// Tab borders with Increase Contrast (TAB-076).
        case tabBorder
        /// Different items of a comparison, and items on one side only (CMP-003).
        case comparisonDifferent, comparisonOneSided
        /// The row fills of a text or byte comparison (CMP-006).
        case comparisonDifferentFill, comparisonInlineFill, comparisonOneSidedFill, comparisonGapFill
    }

    /// The value of a custom token in an appearance kind (thread-safe; the dynamic colours call it
    /// whenever AppKit resolves them, tests call it for the Increase Contrast kinds, which cannot be
    /// instantiated as `NSAppearance` without the system setting).
    public static func value(_ token: Token, in kind: AppearanceKind) -> NSColor {
        switch token {
        case .secondaryTextHighContrast:
            return kind.isDark ? NSColor(white: 1, alpha: 0.65) : NSColor(white: 0, alpha: 0.65)
        case .ghostedName:
            let label = resolve(.labelColor, in: kind)
            return label.withAlphaComponent(label.alphaComponent * ghostedNameAlphaFactor)
        case .compressedName:
            return kind.isDark ? resolve(.systemBlue, in: kind) : NSColor(srgbRed: 0x00 / 255, green: 0x40 / 255, blue: 0xC0 / 255, alpha: 1)
        case .encryptedName:
            return kind.isDark ? resolve(.systemGreen, in: kind) : NSColor(srgbRed: 0x1A / 255, green: 0x7F / 255, blue: 0x37 / 255, alpha: 1)
        case .separator:
            return kind.isHighContrast ? resolve(.labelColor, in: kind).withAlphaComponent(0.45) : resolve(.separatorColor, in: kind)
        case .separatorHighContrast:
            return resolve(.labelColor, in: kind).withAlphaComponent(0.45)
        case .hoverFill:
            let base = resolve(.quaternaryLabelColor, in: kind)
            return base.withAlphaComponent(base.alphaComponent * 0.5)
        case .hoverBorder:
            return resolve(.labelColor, in: kind).withAlphaComponent(0.45)
        case .buttonHoverFill:
            return NSColor(white: kind.isDark ? 1 : 0, alpha: kind.isHighContrast ? 0.16 : (kind.isDark ? 0.11 : 0.08))
        case .buttonPressedFill:
            return NSColor(white: kind.isDark ? 1 : 0, alpha: kind.isHighContrast ? 0.26 : (kind.isDark ? 0.19 : 0.15))
        case .capacityTrackBorder:
            return kind.isDark ? NSColor(white: 1, alpha: 0.5) : NSColor(white: 0, alpha: 0.5)
        case .dropTargetFill:
            return resolve(.selectedContentBackgroundColor, in: kind).withAlphaComponent(kind.isHighContrast ? 0.3 : 0.18)
        case .buttonBorder:
            return resolve(.labelColor, in: kind).withAlphaComponent(kind.isHighContrast ? 0.8 : 0.45)
        case .tabSelectedFill:
            return kind.isDark ? NSColor(white: 1, alpha: kind.isHighContrast ? 0.24 : 0.16) : NSColor(white: 0, alpha: kind.isHighContrast ? 0.16 : 0.1)
        case .tabHoverFill:
            return kind.isDark ? NSColor(white: 1, alpha: 0.07) : NSColor(white: 0, alpha: 0.045)
        case .tabBorder:
            return resolve(.labelColor, in: kind).withAlphaComponent(0.45)
        case .comparisonDifferent:
            return kind.isDark ? resolve(.systemOrange, in: kind) : NSColor(srgbRed: 0xA0 / 255, green: 0x48 / 255, blue: 0x00 / 255, alpha: 1)
        case .comparisonOneSided:
            let accent = resolve(.controlAccentColor, in: kind)
            return accent.blended(withFraction: kind.isDark ? 0.45 : 0.4, of: kind.isDark ? .white : .black) ?? accent
        case .comparisonDifferentFill:
            return resolve(.systemOrange, in: kind).withAlphaComponent(kind.isDark ? 0.16 : 0.12)
        case .comparisonInlineFill:
            return resolve(.systemOrange, in: kind).withAlphaComponent(kind.isDark ? 0.42 : 0.36)
        case .comparisonOneSidedFill:
            return resolve(.controlAccentColor, in: kind).withAlphaComponent(kind.isDark ? 0.24 : 0.14)
        case .comparisonGapFill:
            return resolve(.labelColor, in: kind).withAlphaComponent(kind.isHighContrast ? 0.12 : 0.05)
        }
    }

    // MARK: Palette

    /// The tokens that depend on the environment and settings besides the appearance.
    public struct Palette: Hashable, Sendable {
        /// Secondary text uses ``secondaryTextHighContrast`` (A11Y-G093 a).
        public var increasesTextContrast: Bool
        /// Increase Contrast is on (borders around selection, hover and capacity track).
        public var increasesContrast: Bool

        /// A palette.
        public init(increasesTextContrast: Bool = false, increasesContrast: Bool = false) {
            self.increasesTextContrast = increasesTextContrast
            self.increasesContrast = increasesContrast
        }

        /// The palette of an accessibility environment.
        @MainActor
        public init(_ environment: AccessibilityEnvironment) {
            self.init(increasesTextContrast: environment.increasesTextContrast, increasesContrast: environment.increasesContrast)
        }

        /// The secondary text colour.
        public var secondaryText: NSColor { increasesTextContrast ? Theme.secondaryTextHighContrast : Theme.secondaryText }

        /// The separator colour (`labelColor` at 45 % with Increase Contrast).
        public var separator: NSColor { increasesContrast ? Theme.separatorHighContrast : Theme.separator }

        /// Whether selections draw the 1-pt border.
        public var drawsSelectionBorder: Bool { increasesContrast }

        /// Whether hover highlights draw a border.
        public var drawsHoverBorder: Bool { increasesContrast }

        /// Whether the capacity track draws its border in `appearance` (light mode or Increase Contrast).
        public func drawsCapacityTrackBorder(in kind: AppearanceKind) -> Bool { increasesContrast || kind.isHighContrast || !kind.isDark }
    }

    // MARK: Helpers

    /// The dynamic colour of a custom token.
    public static func dynamic(_ token: Token) -> NSColor {
        dynamic(token.rawValue) { kind in value(token, in: kind) }
    }

    /// A dynamic colour whose value is computed per appearance kind.
    ///
    /// The provider runs on the drawing thread (AppKit calls dynamic providers wherever a colour
    /// is resolved); it must only use thread-safe colour APIs such as `resolve(_:in:)`.
    public static func dynamic(_ name: String, _ provider: @escaping @Sendable (AppearanceKind) -> NSColor) -> NSColor {
        NSColor(name: NSColor.Name("MacExplorer.\(name)")) { appearance in provider(AppearanceKind(appearance)) }
    }

    /// `color` resolved in the appearance of `kind` (sRGB).
    public static func resolve(_ color: NSColor, in kind: AppearanceKind) -> NSColor {
        guard let appearance = NSAppearance(named: kind.appearanceName) else { return color }
        return resolve(color, in: appearance)
    }

    /// `color` resolved in `appearance` (sRGB).
    public static func resolve(_ color: NSColor, in appearance: NSAppearance) -> NSColor {
        var resolved = color
        appearance.performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB) ?? color
        }
        return resolved
    }

    /// The WCAG contrast of `foreground` on `background`, both resolved in `kind`.
    public static func contrast(of foreground: NSColor, on background: NSColor = contentBackground, in kind: AppearanceKind) -> Double? {
        guard let appearance = NSAppearance(named: kind.appearanceName),
              let front = ContrastMath.RGBA(foreground, in: appearance),
              var back = ContrastMath.RGBA(background, in: appearance) else { return nil }
        back.alpha = 1
        return ContrastMath.contrastRatio(front, on: back)
    }
}
