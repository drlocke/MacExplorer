import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The collection layouts (VIEW-002 … VIEW-009, VIEWS-G244).
nonisolated enum GridStyle: Hashable, Sendable {
    /// Medium, Large and Extra large icons (32–256 pt): label below, or to the right with
    /// Label position Right (VIEWS-G244).
    case icons(labelOnRight: Bool)
    /// Small icons (16–31 pt, drawn at the actual size, D-65): single-line label to the right,
    /// row-major.
    case smallIcons
    /// List: small icons in columns, horizontal scrolling (VIEW-006).
    case list
    /// Tiles: 48-pt icon, name and two property lines (VIEW-008).
    case tiles
    /// Content: one row per item with property blocks (VIEW-009).
    case content

    /// The style of a layout and icon size.
    init(layout: ViewLayout, iconSize: Double, labelPosition: ViewSettings.LabelPosition) {
        switch layout {
        case .extraLargeIcons, .largeIcons, .mediumIcons, .smallIcons:
            self = iconSize < 32 ? .smallIcons : .icons(labelOnRight: labelPosition == .right)
        case .list: self = .list
        case .tiles: self = .tiles
        case .content: self = .content
        case .details: self = .list
        }
    }

    /// The selection shape (VIEW-142): icons a rounded rectangle behind the icon and a pill
    /// behind the label; Tiles, Small icons and List a rounded rectangle around the item; Content
    /// the full row.
    var shape: ItemStyle.Shape {
        switch self {
        case .icons: .icon
        case .smallIcons, .list, .tiles: .tile
        case .content: .row
        }
    }

    /// Whether the style is one of the icon sizes from 32 pt (label below or to the right).
    var isIconStyle: Bool {
        if case .icons = self { return true }
        return false
    }

    /// Whether the label sits below the icon (Medium, Large, Extra large icons, VIEW-014).
    var hasLabelBelow: Bool { self == .icons(labelOnRight: false) }

    /// Whether the name sits right of the icon on one line (rows of Small icons and List).
    var isSingleLineRow: Bool {
        switch self {
        case .smallIcons, .list: true
        default: false
        }
    }

    /// The reuse identifier of the item views.
    var reuseIdentifier: NSUserInterfaceItemIdentifier {
        switch self {
        case .icons(let right): NSUserInterfaceItemIdentifier(right ? "grid.item.iconRight" : "grid.item.icon")
        case .smallIcons: NSUserInterfaceItemIdentifier("grid.item.small")
        case .list: NSUserInterfaceItemIdentifier("grid.item.list")
        case .tiles: NSUserInterfaceItemIdentifier("grid.item.tile")
        case .content: NSUserInterfaceItemIdentifier("grid.item.content")
        }
    }

    /// The accessibility role of the items (A11Y-G005): cells in grids, groups in rows.
    var itemRole: NSAccessibility.Role {
        switch self {
        case .icons, .smallIcons: .cell
        case .list, .tiles, .content: .group
        }
    }
}

/// Everything the collection layout needs to draw and measure items for the current settings:
/// style, icon size, fonts and line heights, label rules, the options of the view and the
/// ``GridMetrics`` of the geometry (§5.3, VIEW-002 … VIEW-014, VIEW-012, VIEWS-G241 … VIEWS-G246,
/// A11Y-G083, A11Y-G103).
@MainActor
struct GridPresentation: Equatable {
    /// The style.
    var style: GridStyle
    /// The icon edge (16–256 pt, drawn at the actual size, D-65).
    var iconSize: CGFloat
    /// The item-name size of the layout family (VIEWS-G241).
    var nameFontSize: CGFloat
    /// The line height of the name font.
    var nameLineHeight: CGFloat
    /// The secondary size (Tiles and Content lines, item info).
    var secondaryFontSize: CGFloat
    /// The line height of the secondary font.
    var secondaryLineHeight: CGFloat
    /// The lines of a name (2 below icons, 3 to the right, 1 in rows).
    var nameLines: Int
    /// The width of the name.
    var labelWidth: CGFloat
    /// The label padding inside cells (VIEW-012).
    var labelPadding: CGFloat
    /// Item info under names (icons, VIEWS-G242).
    var showsItemInfo: Bool
    /// Check boxes (VIEW-191).
    var showsCheckBoxes: Bool
    /// Finder tag dots (VIEW-210).
    var showsTagDots: Bool
    /// Thumbnails instead of type icons (VIEW-151 … VIEW-154, VIEWS-G243, VIEW-100).
    var requestsThumbnails: Bool
    /// Folder icons show their contents (VIEW-155).
    var showsFolderPreviews: Bool
    /// The truncation rule (VIEW-014).
    var truncation: NameTruncation
    /// Single-click mode underlining (VIEW-092).
    var underline: AppSettings.SingleClickUnderline?
    /// Hidden items are shown (and ghosted, VIEW-140).
    var showsHiddenItems: Bool
    /// The base metrics (the Content row height follows the width, see ``metrics(forWidth:)``).
    var metrics: GridMetrics
    /// Content: the row height when the right block sits beside the name and when it moves
    /// under it (narrower than ``contentNarrowWidth``); one secondary line more with the
    /// snippet line of search results (VIEW-009: 69 pt and 95 pt at the default text size).
    var contentRowHeights: (normal: CGFloat, narrow: CGFloat)
    /// Content: search results show the match snippet line under the name's lines (SRCH-024).
    var showsSnippetLine = false
    /// Content: the space after the right block, so the overlay scroller never covers it
    /// (A11Y-G103; the full-width rows reach under the scroller like Details rows).
    var contentTrailingPadding: CGFloat = 12

    /// Rows narrower than this put Content's right block under the left lines (VIEW-009).
    static let contentNarrowWidth: CGFloat = 480
    /// The widest List column (VIEW-006).
    static let maximumListColumnWidth: CGFloat = 360
    /// The Tiles tile at the default text size (VIEW-008).
    static let tileSize = CGSize(width: 260, height: 56)
    /// The Tiles and Content icon (§5.3 resolved note 1).
    static let tileIconSize: CGFloat = 48
    /// The Content row: 48-pt icons in 64-pt rows (§5.3 resolved note 1).
    static let contentMinimumRowHeight: CGFloat = 64
    /// The gap between a row's icon and its name.
    static let iconLabelGap: CGFloat = 6

    static func == (lhs: GridPresentation, rhs: GridPresentation) -> Bool {
        lhs.style == rhs.style && lhs.iconSize == rhs.iconSize && lhs.nameFontSize == rhs.nameFontSize && lhs.nameLineHeight == rhs.nameLineHeight
            && lhs.secondaryFontSize == rhs.secondaryFontSize && lhs.nameLines == rhs.nameLines && lhs.labelWidth == rhs.labelWidth
            && lhs.labelPadding == rhs.labelPadding && lhs.showsItemInfo == rhs.showsItemInfo && lhs.showsCheckBoxes == rhs.showsCheckBoxes
            && lhs.showsTagDots == rhs.showsTagDots && lhs.requestsThumbnails == rhs.requestsThumbnails
            && lhs.showsFolderPreviews == rhs.showsFolderPreviews && lhs.truncation == rhs.truncation && lhs.underline == rhs.underline
            && lhs.showsHiddenItems == rhs.showsHiddenItems && lhs.metrics == rhs.metrics
            && lhs.contentRowHeights.normal == rhs.contentRowHeights.normal && lhs.contentRowHeights.narrow == rhs.contentRowHeights.narrow
            && lhs.contentTrailingPadding == rhs.contentTrailingPadding && lhs.showsSnippetLine == rhs.showsSnippetLine
    }

    /// The name font.
    var nameFont: NSFont { NSFont.systemFont(ofSize: nameFontSize) }
    /// The secondary font.
    var secondaryFont: NSFont { NSFont.systemFont(ofSize: secondaryFontSize) }
    /// The item-info font (2 pt smaller than the name, VIEWS-G242).
    var infoFont: NSFont { NSFont.systemFont(ofSize: max(Typography.minimumSecondarySize, nameFontSize - 2)) }

    /// The width of the check box slot in rows (VIEW-191).
    var checkBoxSlot: CGFloat { showsCheckBoxes && (style.isSingleLineRow || style == .content) ? CheckboxOverlay.edge + 6 : 0 }

    /// The metrics for a viewport width (Content grows its rows when narrow).
    func metrics(forWidth width: CGFloat) -> GridMetrics {
        guard style == .content else { return metrics }
        var result = metrics
        let rowWidth = width - metrics.insets.left - metrics.insets.right
        result.itemSize.height = rowWidth < Self.contentNarrowWidth ? contentRowHeights.narrow : contentRowHeights.normal
        return result
    }

    /// Whether Content rows of `width` are narrow.
    func isNarrowContent(width: CGFloat) -> Bool {
        style == .content && width < Self.contentNarrowWidth
    }

    /// The presentation of a view.
    ///
    /// - Parameters:
    ///   - layout: the view layout.
    ///   - view: the folder's view settings.
    ///   - settings: the app settings.
    ///   - typography: the text scale's typography.
    ///   - showsThumbnails: the resolver's thumbnail decision (VIEWS-G243), `nil` = the settings.
    ///   - showsFolderPreviews: the resolver's folder-preview decision (VIEW-155).
    ///   - scrollerWidth: the overlay scroller width the trailing or bottom padding reserves (A11Y-G103).
    ///   - showsSnippets: Content rows of search results with content terms get the snippet line
    ///     (VIEW-009, SRCH-024).
    static func make(layout: ViewLayout, view: ViewSettings, settings: AppSettings, typography: Typography, showsThumbnails: Bool?,
                     showsFolderPreviews: Bool?, scrollerWidth: CGFloat = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay),
                     showsSnippets: Bool = false) -> GridPresentation {
        let style = GridStyle(layout: layout, iconSize: view.iconSize, labelPosition: view.labelPosition)
        let family = AppSettings.LayoutFamily(layout: layout == .details ? .list : layout)
        let textSizes = settings[AppSettings.Keys.viewTextSizePerLayout]
        let isCompact = settings[AppSettings.Keys.viewCompactView]
        let designMetrics = Metrics(typography: typography, isCompact: isCompact)
        let nameSize = typography.itemNameSize(for: family, textSizePerLayout: textSizes)
        let nameLine = Typography.lineHeight(of: NSFont.systemFont(ofSize: nameSize))
        let secondarySize = typography.secondarySize(forItemNameSize: nameSize)
        let secondaryLine = Typography.lineHeight(of: NSFont.systemFont(ofSize: secondarySize))
        let infoLine = Typography.lineHeight(of: NSFont.systemFont(ofSize: max(Typography.minimumSecondarySize, nameSize - 2)))
        let isIconLayout = layout.isIconLayout
        let spacing = designMetrics.gridSpacing(factor: isIconLayout ? view.gridSpacing : 1)
        let padding = designMetrics.gridLabelPadding
        let edge: CGFloat = isCompact ? 8 : 12
        let headerHeight = max(24, (typography.lineHeight(.headline) + 10).rounded(.up))
        let showsCheckBoxes = settings[AppSettings.Keys.viewItemCheckBoxes]
        let checkBoxSlot = CheckboxOverlay.edge + 6
        let rowTextHeight = (nameLine * 1.25).rounded(.up) + (isCompact ? 2 : 4)
        let showsItemInfo = isIconLayout && view.showItemInfo
        let thumbnailsAllowed = showsThumbnails ?? (view.showIconPreview && !settings[AppSettings.Keys.viewAlwaysShowIcons])
        let folderPreviewsAllowed = showsFolderPreviews ?? (settings[AppSettings.Keys.viewIconsFolderContentPreviews] && !settings[AppSettings.Keys.viewAlwaysShowIcons])
        let verticalInsets = GridInsets(top: edge, left: edge, bottom: edge, right: max(edge, scrollerWidth + 2))

        var iconSize: CGFloat
        var nameLines = 1
        var labelWidth: CGFloat
        var metrics: GridMetrics
        var contentHeights: (CGFloat, CGFloat) = (0, 0)
        var requestsThumbnails = false
        var folderPreviews = false
        switch style {
        case .icons(let labelOnRight):
            iconSize = CGFloat(min(max(view.iconSize, 32), 256)).rounded()
            requestsThumbnails = thumbnailsAllowed
            folderPreviews = folderPreviewsAllowed
            let infoHeight = showsItemInfo ? infoLine : 0
            if labelOnRight {
                nameLines = 3
                labelWidth = 2 * iconSize
                let width = padding + iconSize + 8 + labelWidth + padding
                let height = 2 * padding + max(iconSize, CGFloat(nameLines) * nameLine + infoHeight)
                metrics = GridMetrics(flow: .rows, itemSize: CGSize(width: width, height: height.rounded(.up)), interitemSpacing: spacing,
                                      lineSpacing: spacing, insets: verticalInsets, headerHeight: headerHeight, headerSpacing: 4, sectionSpacing: spacing)
            } else {
                nameLines = Metrics.iconLabelLines
                // Labels at least 8 ems wide, so typical names ("report-10.docx") keep one line.
                let width = max(iconSize, (nameSize * 8).rounded()) + 2 * padding
                labelWidth = width - 2 * padding
                let height = padding + iconSize + 4 + CGFloat(nameLines) * nameLine + infoHeight + padding
                metrics = GridMetrics(flow: .rows, itemSize: CGSize(width: width, height: height.rounded(.up)), interitemSpacing: spacing,
                                      lineSpacing: spacing, insets: verticalInsets, headerHeight: headerHeight, headerSpacing: 4, sectionSpacing: spacing)
            }
        case .smallIcons:
            iconSize = CGFloat(min(max(view.iconSize, 16), 31)).rounded()
            labelWidth = (nameSize * 16).rounded()
            let slot = showsCheckBoxes ? checkBoxSlot : 0
            let width = 4 + slot + iconSize + iconLabelGap + labelWidth + 4
            let height = max(iconSize + 6, rowTextHeight)
            metrics = GridMetrics(flow: .rows, itemSize: CGSize(width: width, height: height), interitemSpacing: spacing,
                                  lineSpacing: max(0, (spacing / 4).rounded()), insets: verticalInsets, headerHeight: headerHeight, headerSpacing: 4,
                                  sectionSpacing: spacing)
        case .list:
            iconSize = 16
            labelWidth = PresentationDefaults.listMinimumLabelWidth
            let slot = showsCheckBoxes ? checkBoxSlot : 0
            let width = 4 + slot + iconSize + iconLabelGap + labelWidth + 8
            let height = max(iconSize + 6, rowTextHeight)
            metrics = GridMetrics(flow: .columns, itemSize: CGSize(width: width, height: height), interitemSpacing: isCompact ? 8 : 16, lineSpacing: 0,
                                  insets: GridInsets(top: edge, left: edge, bottom: max(edge, scrollerWidth + 2), right: edge),
                                  headerHeight: headerHeight, headerSpacing: 4, sectionSpacing: isCompact ? 12 : 24,
                                  maximumColumnWidth: maximumListColumnWidth)
        case .tiles:
            iconSize = tileIconSize
            requestsThumbnails = thumbnailsAllowed
            let factor = nameSize / Typography.bodySize
            let width = (tileSize.width * factor).rounded()
            let height = max(iconSize + 8, (nameLine + 2 * secondaryLine).rounded(.up) + 2 * Metrics.contentRowPadding)
            labelWidth = width - (8 + iconSize + 8) - 8
            metrics = GridMetrics(flow: .rows, itemSize: CGSize(width: width, height: height), interitemSpacing: spacing,
                                  lineSpacing: max(2, (spacing / 2).rounded()), insets: verticalInsets, headerHeight: headerHeight, headerSpacing: 4,
                                  sectionSpacing: spacing)
        case .content:
            iconSize = tileIconSize
            requestsThumbnails = thumbnailsAllowed
            // Two secondary lines (four when narrow), one more for the snippet line.
            let snippetLine = showsSnippets ? 1 : 0
            let normal = max(designMetrics.contentRowHeight(secondaryLines: 2 + snippetLine, textSizePerLayout: textSizes), contentMinimumRowHeight)
            let narrow = max(designMetrics.contentRowHeight(secondaryLines: 4 + snippetLine, textSizePerLayout: textSizes), contentMinimumRowHeight)
            contentHeights = (normal, narrow)
            labelWidth = 0
            // Full-width rows like Details (the selection spans the view); the headers and the
            // row contents keep an 8-pt inset, the right block clears the overlay scroller.
            metrics = GridMetrics(flow: .rows, itemSize: CGSize(width: 320, height: normal), interitemSpacing: 0, lineSpacing: 0,
                                  insets: GridInsets(top: 0, left: 0, bottom: edge, right: 0), headerHeight: headerHeight,
                                  headerSpacing: 0, sectionSpacing: 6, fillsWidth: true, headerHorizontalInset: 8)
        }
        let underline: AppSettings.SingleClickUnderline? = settings[AppSettings.Keys.generalClickItems] == .singleClick
            ? settings[AppSettings.Keys.generalSingleClickUnderline] : nil
        var presentation = GridPresentation(
            style: style, iconSize: iconSize, nameFontSize: nameSize, nameLineHeight: nameLine, secondaryFontSize: secondarySize,
            secondaryLineHeight: secondaryLine, nameLines: nameLines, labelWidth: labelWidth, labelPadding: padding, showsItemInfo: showsItemInfo,
            showsCheckBoxes: showsCheckBoxes, showsTagDots: settings[AppSettings.Keys.viewIconsTagDots], requestsThumbnails: requestsThumbnails,
            showsFolderPreviews: folderPreviews, truncation: settings[AppSettings.Keys.viewTruncateInMiddle] ? .middle : .tail, underline: underline,
            showsHiddenItems: settings[AppSettings.Keys.viewShowHiddenItems], metrics: metrics, contentRowHeights: contentHeights,
            contentTrailingPadding: max(12, (scrollerWidth + 4).rounded(.up))
        )
        presentation.showsSnippetLine = showsSnippets && style == .content
        return presentation
    }

    /// The width a List item needs for a name of `textWidth` (VIEW-006).
    func listItemWidth(textWidth: CGFloat, hasTags: Bool) -> CGFloat {
        let dots = hasTags && showsTagDots ? Metrics.tagDotDiameter(forFontSize: nameFontSize) * 2 + 8 : 0
        return 4 + checkBoxSlot + iconSize + Self.iconLabelGap + textWidth + dots + 8
    }
}

/// Fixed values of the collection layouts.
nonisolated enum PresentationDefaults {
    /// The narrowest name of a List column.
    static let listMinimumLabelWidth: CGFloat = 60
}
