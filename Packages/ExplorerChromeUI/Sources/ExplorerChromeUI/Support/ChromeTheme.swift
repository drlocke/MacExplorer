import AppKit
import ExplorerDesign
import Foundation

/// The colour tokens and metrics of the window chrome that ExplorerDesign does not define yet
/// (TAB-012, TAB-076, NAV-010). Every colour is a dynamic `NSColor` built with
/// `Theme.dynamic(_:_:)`, so appearance and Increase Contrast changes apply live.
///
/// The tab tokens follow TAB-012: the active tab draws ``tabSelectedFill`` (the tint of the
/// selected glass material; with Reduce Transparency the chrome underneath is opaque, so the fill
/// composites to an opaque colour), a hovered inactive tab draws only ``tabHoverFill``. Both
/// reach the contrast of A11Y-G091 against the chrome background in light and dark mode.
public nonisolated enum ChromeTheme {
    /// The fill of the active tab: white in light mode, a light veil in dark mode.
    public static let tabSelectedFill = Theme.dynamic("chrome.tabSelectedFill") { kind in value(.tabSelectedFill, in: kind) }
    /// The fill of a hovered inactive tab.
    public static let tabHoverFill = Theme.dynamic("chrome.tabHoverFill") { kind in value(.tabHoverFill, in: kind) }
    /// The border of tabs with Increase Contrast (TAB-076).
    public static let tabBorder = Theme.dynamic("chrome.tabBorder") { kind in value(.tabBorder, in: kind) }
    /// The capsule behind the breadcrumb bar and the address field.
    public static let addressCapsuleFill = Theme.dynamic("chrome.addressCapsuleFill") { kind in value(.addressCapsuleFill, in: kind) }
    /// The capsule border.
    public static let addressCapsuleBorder = Theme.dynamic("chrome.addressCapsuleBorder") { kind in value(.addressCapsuleBorder, in: kind) }
    /// The hover fill of breadcrumb segments and chevrons (Increase Contrast: stronger).
    public static let segmentHoverFill = Theme.dynamic("chrome.segmentHoverFill") { kind in value(.segmentHoverFill, in: kind) }
    /// Breadcrumb separators (`chevron.right`), high-contrast with Increase Contrast (NAV-160).
    public static let segmentSeparator = Theme.dynamic("chrome.segmentSeparator") { kind in value(.segmentSeparator, in: kind) }
    /// The address bar's inline error tint (NAV-052).
    public static let addressErrorBorder = NSColor.systemRed

    /// The chrome tokens.
    public enum Token: String, Hashable, Sendable, CaseIterable {
        case tabSelectedFill, tabHoverFill, tabBorder, addressCapsuleFill, addressCapsuleBorder, segmentHoverFill, segmentSeparator
    }

    /// Every token by name (tests resolve them in every appearance).
    public static var tokens: [Token: NSColor] {
        [.tabSelectedFill: tabSelectedFill, .tabHoverFill: tabHoverFill, .tabBorder: tabBorder, .addressCapsuleFill: addressCapsuleFill,
         .addressCapsuleBorder: addressCapsuleBorder, .segmentHoverFill: segmentHoverFill, .segmentSeparator: segmentSeparator]
    }

    /// The value of a token in an appearance kind (thread-safe).
    public static func value(_ token: Token, in kind: Theme.AppearanceKind) -> NSColor {
        switch token {
        case .tabSelectedFill:
            // The tab tokens are ExplorerDesign's (TAB-012, TAB-076): the chrome underneath is
            // white (light) or near black (dark) on macOS 26/27, so the raised tab is a veil that
            // differs from it in both appearances.
            return Theme.value(.tabSelectedFill, in: kind)
        case .tabHoverFill:
            return Theme.value(.tabHoverFill, in: kind)
        case .tabBorder:
            return Theme.value(.tabBorder, in: kind)
        case .addressCapsuleFill:
            // Semantic system colours (OPS-052): a light veil of the label colour in dark mode,
            // the text background (white) in light mode.
            return kind.isDark ? Theme.resolve(.labelColor, in: kind).withAlphaComponent(0.08)
                : Theme.resolve(.textBackgroundColor, in: kind).withAlphaComponent(0.72)
        case .addressCapsuleBorder:
            return Theme.resolve(.labelColor, in: kind).withAlphaComponent(kind.isHighContrast ? 0.6 : 0.12)
        case .segmentHoverFill:
            let base = Theme.resolve(.labelColor, in: kind)
            return base.withAlphaComponent(kind.isHighContrast ? 0.18 : 0.08)
        case .segmentSeparator:
            return kind.isHighContrast ? Theme.resolve(.labelColor, in: kind) : Theme.resolve(.tertiaryLabelColor, in: kind)
        }
    }

    // MARK: Metrics

    /// The corner radius of tabs.
    public static let tabCornerRadius: CGFloat = 7
    /// The glyph size of chrome icon buttons (Back, Forward, Up, Refresh, +, chevrons).
    public static let buttonSymbolPointSize: CGFloat = 13
    /// The size of location icons in tabs and the address bar.
    public static let locationIconSize: CGFloat = 16
    /// The smallest width of the address bar (NAV-010).
    public static let minimumAddressBarWidth: CGFloat = 200
    /// The width range of the search field (SRCH-001).
    public static let searchFieldWidthRange: ClosedRange<CGFloat> = 140 ... 600
    /// The default search field width.
    public static let defaultSearchFieldWidth: CGFloat = 240
    /// The width of the address/search splitter's hit area.
    public static let splitterWidth: CGFloat = 8
    /// Space at the trailing end of the tab strip that always drags the window.
    public static let minimumStripDragSpace: CGFloat = 40
    /// The gap between the zoom button and the first tab (§5.2).
    public static let trafficLightGap: CGFloat = 12
    /// The inline leading inset of the chrome when no traffic lights sit in the row (full screen).
    public static let fullScreenLeadingInset: CGFloat = 8
}
