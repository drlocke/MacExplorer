import AppKit
import ExplorerCore
import Foundation

/// The type tokens of MacExplorer at one text scale (A11Y-G081, A11Y-G083, VIEWS-G241).
///
/// Custom views never use literal point sizes; they take fonts and line heights from here and
/// derive every height from the line heights, so all text scales up to 225 % lay out without
/// clipping. 100 % is the 13-pt body of §5.3; secondary text is 11 pt and never below 10 pt.
///
/// Line heights come from `NSLayoutManager.defaultLineHeight(for:)` (16 pt for the 13-pt system
/// font, 13 pt for 11 pt), the metric the layout formulas of VIEW-009 and A11Y-G083 are defined with.
public struct Typography: Hashable, Sendable {
    /// The type roles.
    public enum Role: String, Hashable, Sendable, CaseIterable {
        /// Item names and body text (13 pt at 100 %).
        case body
        /// Secondary text: columns, Tiles and Content lines (11 pt, never below 10 pt).
        case secondary
        /// Section and group headers (13 pt semibold).
        case headline
        /// Small annotations such as badge captions (10 pt, never below 10 pt).
        case caption
        /// The status bar (11 pt, never below 10 pt).
        case statusBar
    }

    /// The base sizes at 100 %.
    public static let bodySize: CGFloat = 13
    /// The base secondary size at 100 %.
    public static let secondarySize: CGFloat = 11
    /// The base caption size at 100 %.
    public static let captionSize: CGFloat = 10
    /// The smallest size secondary, caption and status-bar text may take.
    public static let minimumSecondarySize: CGFloat = 10

    /// The text scale (clamped to 85–225 %).
    public let scale: Double

    /// Tokens at a scale.
    public init(scale: Double = 1) {
        self.scale = TextScale.clamped(scale)
    }

    /// The point size of a role.
    public func pointSize(_ role: Role) -> CGFloat {
        let factor = CGFloat(scale)
        switch role {
        case .body, .headline: return Self.bodySize * factor
        case .secondary, .statusBar: return max(Self.minimumSecondarySize, Self.secondarySize * factor)
        case .caption: return max(Self.minimumSecondarySize, Self.captionSize * factor)
        }
    }

    /// The font of a role.
    public func font(_ role: Role) -> NSFont {
        let size = pointSize(role)
        switch role {
        case .headline: return NSFont.systemFont(ofSize: size, weight: .semibold)
        default: return NSFont.systemFont(ofSize: size)
        }
    }

    /// The item-name size of a layout family: `view.textSizePerLayout` (10–16 pt; icons 12,
    /// others 13) multiplied by the scale (VIEWS-G241).
    public func itemNameSize(for family: AppSettings.LayoutFamily, textSizePerLayout: [String: Int] = AppSettings.defaultTextSizePerLayout) -> CGFloat {
        let base = min(max(textSizePerLayout[family.rawValue] ?? family.defaultTextSize, 10), 16)
        return CGFloat(base) * CGFloat(scale)
    }

    /// The item-name font of a layout family.
    public func itemNameFont(for family: AppSettings.LayoutFamily, textSizePerLayout: [String: Int] = AppSettings.defaultTextSizePerLayout) -> NSFont {
        NSFont.systemFont(ofSize: itemNameSize(for: family, textSizePerLayout: textSizePerLayout))
    }

    /// The secondary size that goes with an item-name size (2 pt smaller, never below 10 pt).
    public func secondarySize(forItemNameSize size: CGFloat) -> CGFloat {
        max(Self.minimumSecondarySize, size - 2 * CGFloat(scale))
    }

    /// The line height of a role.
    @MainActor
    public func lineHeight(_ role: Role) -> CGFloat { Self.lineHeight(of: font(role)) }

    /// The default line height of a font (cached per font name and size).
    @MainActor
    public static func lineHeight(of font: NSFont) -> CGFloat {
        let key = LineHeightKey(name: font.fontName, size: font.pointSize)
        if let cached = lineHeights[key] { return cached }
        let height = NSLayoutManager().defaultLineHeight(for: font)
        lineHeights[key] = height
        return height
    }

    private struct LineHeightKey: Hashable {
        var name: String
        var size: CGFloat
    }

    @MainActor private static var lineHeights: [LineHeightKey: CGFloat] = [:]
}
