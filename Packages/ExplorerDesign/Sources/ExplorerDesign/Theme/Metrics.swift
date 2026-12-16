import AppKit
import ExplorerCore
import Foundation

/// Layout metrics of the item views and the chrome (§5.3, VIEW-012, A11Y-G066, A11Y-G083,
/// VIEWS-G241).
///
/// Fixed values are the Apple HIG and WCAG minimums and the icon sizes of the layouts; every
/// height that contains text derives from ``Typography`` line heights, so it follows the text
/// scale and the per-layout text size.
public struct Metrics: Hashable, Sendable {
    // MARK: Fixed metrics

    /// The smallest hit target of an icon-only control (Apple HIG, A11Y-G066).
    public static let minimumHitTarget: CGFloat = 20
    /// The hit target used wherever the layout allows it (WCAG 2.5.8).
    public static let preferredHitTarget: CGFloat = 24
    /// The standard command-bar button height.
    public static let commandBarButtonHeight: CGFloat = 28
    /// The width of the extra focus outline with Increase Contrast (A11Y-G048).
    public static let focusOutlineWidth: CGFloat = 2
    /// The width of the selection and hover borders with Increase Contrast (VIEW-142, A11Y-G090).
    public static let contrastBorderWidth: CGFloat = 1
    /// The width of button borders with Show Borders (A11Y-G091).
    public static let buttonBorderWidth: CGFloat = 1
    /// The corner radius of the selection behind icons (VIEW-142).
    public static let iconSelectionCornerRadius: CGFloat = 5
    /// The corner radius of tile selections (VIEW-142).
    public static let tileSelectionCornerRadius: CGFloat = 6
    /// The corner radius of HUDs and balloons.
    public static let hudCornerRadius: CGFloat = 8
    /// The padding of Details rows at 100 %: normal and compact (VIEW-012, VIEWS-G241).
    public static let detailsRowPadding: CGFloat = 4
    /// The compact Details row padding.
    public static let compactDetailsRowPadding: CGFloat = 2
    /// The vertical padding of Content rows (VIEW-009).
    public static let contentRowPadding: CGFloat = 7
    /// The icon-grid inter-item spacing: normal and compact (VIEW-012), before the per-folder
    /// grid spacing factor (VIEWS-G245).
    public static let gridSpacing: CGFloat = 12
    /// The compact icon-grid spacing.
    public static let compactGridSpacing: CGFloat = 6
    /// The label padding of icon-grid items: normal and compact.
    public static let gridLabelPadding: CGFloat = 4
    /// The compact label padding.
    public static let compactGridLabelPadding: CGFloat = 2
    /// The lines of an icon label; three with "Show full names" (A11Y-G083).
    public static let iconLabelLines = 2
    /// The icon label lines with "Show full names".
    public static let iconLabelLinesFullNames = 3
    /// The fewest characters the current breadcrumb segment keeps before "…" (A11Y-G083).
    public static let minimumCurrentSegmentCharacters = 8

    /// The icon size of a layout (§5.3): Extra large 256, Large 96, Medium 48, Small 16, Tiles 48,
    /// Content 48, List and Details 16.
    public static func iconSize(for layout: ViewLayout) -> CGFloat {
        switch layout {
        case .extraLargeIcons: 256
        case .largeIcons: 96
        case .mediumIcons: 48
        case .smallIcons, .list, .details: 16
        case .tiles, .content: 48
        }
    }

    /// A hit rectangle of at least `minimum` × `minimum` points centred on `glyphRect`
    /// (A11Y-G066): the glyph keeps its size, the clickable and accessibility frame grows.
    public static func hitRect(for glyphRect: CGRect, minimum: CGFloat = minimumHitTarget) -> CGRect {
        let width = max(glyphRect.width, minimum)
        let height = max(glyphRect.height, minimum)
        return CGRect(x: glyphRect.midX - width / 2, y: glyphRect.midY - height / 2, width: width, height: height)
    }

    // MARK: Scaled metrics

    /// The typography the metrics derive from.
    public let typography: Typography
    /// `view.compactView` (VIEW-012).
    public let isCompact: Bool

    /// Metrics for a typography and density.
    public init(typography: Typography = Typography(), isCompact: Bool = false) {
        self.typography = typography
        self.isCompact = isCompact
    }

    /// Metrics for a text scale and density.
    public init(scale: Double, isCompact: Bool = false) {
        self.init(typography: Typography(scale: scale), isCompact: isCompact)
    }

    /// The Details row height for an item-name font of `size` points (A11Y-G083, VIEWS-G241):
    /// normal `ceil(lineHeight × 1.25) + 4` (24 pt at 13 pt / 100 %), compact
    /// `ceil(lineHeight + 2 × 2)` (20 pt). Rows always fit the row icon.
    @MainActor
    public func detailsRowHeight(forFontSize size: CGFloat = Typography.bodySize) -> CGFloat {
        let lineHeight = Typography.lineHeight(of: NSFont.systemFont(ofSize: size))
        let normal = (lineHeight * 1.25).rounded(.up) + Self.detailsRowPadding
        let compact = (lineHeight + 2 * Self.compactDetailsRowPadding).rounded(.up)
        let height = isCompact ? min(compact, normal) : normal
        return max(height, detailsRowIconSize + 2)
    }

    /// The Details row height for the Details text size and the current scale.
    @MainActor
    public func detailsRowHeight(textSizePerLayout: [String: Int]) -> CGFloat {
        detailsRowHeight(forFontSize: typography.itemNameSize(for: .details, textSizePerLayout: textSizePerLayout))
    }

    /// The Details row icon: 16 pt up to 130 %, 20 pt up to 175 %, 32 pt above (A11Y-G083).
    public var detailsRowIconSize: CGFloat {
        switch typography.scale {
        case ...1.3: 16
        case ...1.75: 20
        default: 32
        }
    }

    /// The Content row height (VIEW-009): `ceil(nameLine + n × secondaryLine) + 2 × 7` with
    /// `secondaryLines` = 2 (normal), 3 (search snippet), 4 (narrow) or 5 (narrow with snippet);
    /// at least the 48-pt Content icon plus padding.
    @MainActor
    public func contentRowHeight(secondaryLines: Int, textSizePerLayout: [String: Int] = AppSettings.defaultTextSizePerLayout) -> CGFloat {
        let nameSize = typography.itemNameSize(for: .content, textSizePerLayout: textSizePerLayout)
        let nameLine = Typography.lineHeight(of: NSFont.systemFont(ofSize: nameSize))
        let secondaryLine = Typography.lineHeight(of: NSFont.systemFont(ofSize: typography.secondarySize(forItemNameSize: nameSize)))
        let text = (nameLine + CGFloat(max(0, secondaryLines)) * secondaryLine).rounded(.up) + 2 * Self.contentRowPadding
        return max(text, Self.iconSize(for: .content) + 2 * Self.contentRowPadding)
    }

    /// The height of an icon label area: two lines (three with "Show full names") of the icon
    /// layout font (A11Y-G083).
    @MainActor
    public func iconLabelHeight(showsFullNames: Bool = false, textSizePerLayout: [String: Int] = AppSettings.defaultTextSizePerLayout) -> CGFloat {
        let font = typography.itemNameFont(for: .icons, textSizePerLayout: textSizePerLayout)
        let lines = CGFloat(showsFullNames ? Self.iconLabelLinesFullNames : Self.iconLabelLines)
        return (Typography.lineHeight(of: font) * lines).rounded(.up)
    }

    /// The inter-item spacing of icon grids: the normal or compact base × the per-folder grid
    /// spacing factor (0.5–2.0, VIEWS-G245).
    public func gridSpacing(factor: Double = 1) -> CGFloat {
        let clamped = CGFloat(min(max(factor.isFinite ? factor : 1, 0.5), 2))
        return (isCompact ? Self.compactGridSpacing : Self.gridSpacing) * clamped
    }

    /// The label padding of icon-grid items.
    public var gridLabelPadding: CGFloat { isCompact ? Self.compactGridLabelPadding : Self.gridLabelPadding }

    /// The navigation pane row size (VIEW-012): small in compact view.
    public var navigationRowSizeStyle: NSTableView.RowSizeStyle { isCompact ? .small : .default }

    /// The tab strip height: follows the body font, at least 28 pt (A11Y-G083).
    @MainActor
    public var tabHeight: CGFloat { max(Self.commandBarButtonHeight, (typography.lineHeight(.body) + 12).rounded(.up)) }

    /// The navigation bar (address bar) height.
    @MainActor
    public var navigationBarHeight: CGFloat { max(Self.commandBarButtonHeight + 4, (typography.lineHeight(.body) + 16).rounded(.up)) }

    /// The command bar button height (≥ 28 pt).
    @MainActor
    public var commandBarHeight: CGFloat { max(Self.commandBarButtonHeight, (typography.lineHeight(.body) + 12).rounded(.up)) }

    /// The status bar height: follows the status-bar font, at least 22 pt.
    @MainActor
    public var statusBarHeight: CGFloat { max(22, (typography.lineHeight(.statusBar) + 8).rounded(.up)) }

    /// The smallest tab width, grown with the text scale (A11Y-G083).
    public func minimumTabWidth(base: CGFloat) -> CGFloat { (base * CGFloat(typography.scale)).rounded(.up) }

    /// The diameter of Finder tag dots next to a name of `fontSize` points (VIEW-210).
    public static func tagDotDiameter(forFontSize fontSize: CGFloat) -> CGFloat {
        max(6, (fontSize * 0.62).rounded())
    }
}
