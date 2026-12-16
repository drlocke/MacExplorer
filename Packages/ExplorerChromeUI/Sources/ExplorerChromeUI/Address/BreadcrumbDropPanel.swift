import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The hover menu of a breadcrumb chevron or of the overflow button during a drag (NAV-019,
/// P2). AppKit menus cannot take drops, so after hovering a chevron for ``hoverDelay`` its
/// entries (the subfolders, the collapsed ancestors, the top-level locations) appear in a
/// menu-styled panel whose rows are drop targets with the same operations, highlight and drop
/// description as the segments. The panel closes after a drop, when the drag ends, and shortly
/// after the pointer left both the chevron and the panel.
@MainActor
final class BreadcrumbDropPanel: NSPanel {
    /// One row.
    struct Entry: Hashable {
        /// The folder a drop goes into.
        var location: Location
        /// The title.
        var title: String
    }

    /// How long a chevron is hovered before its panel opens.
    static let hoverDelay: TimeInterval = 0.5
    /// How long the panel stays after the pointer left it and the chevron.
    static let closeDelay: TimeInterval = 0.4
    /// The row height at 100 %.
    static let rowHeight: CGFloat = 22

    /// The row height at a text scale: 22 pt, taller when the body text needs it (A11Y-G081).
    static func rowHeight(forTextScale scale: Double) -> CGFloat {
        let font = Typography(scale: scale).font(.body)
        return max(rowHeight, ceil(font.ascender - font.descender + font.leading) + 6)
    }
    /// The most rows shown without scrolling.
    static let visibleRows = 18
    /// The width limits.
    static let widthRange: ClosedRange<CGFloat> = 160...360

    /// The rows in order.
    private(set) var rows: [BreadcrumbDropRow] = []
    /// The chevron the panel belongs to.
    weak var chevron: BreadcrumbChevronView?
    private let surface: GlassSurfaceView
    private let scrollView = NSScrollView()

    init(entries: [Entry], environment: AccessibilityEnvironment?, textScale: Double = 1, icon: (Location) -> NSImage?) {
        surface = GlassSurfaceView(material: .popover, environment: environment)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .popUpMenu
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.transient, .ignoresCycle]
        // The rows follow the app's text size (A11Y-G081): font, icon, height and widest width.
        let scale = CGFloat(TextScale.clamped(textScale))
        let font = Typography(scale: Double(scale)).font(.body)
        let iconSize = (16 * scale).rounded()
        let rowHeight = Self.rowHeight(forTextScale: Double(scale))
        let textWidth = entries.map { ceil(($0.title as NSString).size(withAttributes: [.font: font]).width) }.max() ?? 0
        let width = min(max(textWidth + BreadcrumbDropRow.textInset(iconSize: iconSize) + 16, Self.widthRange.lowerBound),
                        (Self.widthRange.upperBound * scale).rounded())
        let documentHeight = CGFloat(entries.count) * rowHeight
        let height = min(documentHeight, CGFloat(Self.visibleRows) * rowHeight) + 2 * BreadcrumbDropRow.verticalPadding
        let document = FlippedDocumentView(frame: NSRect(x: 0, y: 0, width: width, height: documentHeight))
        for (index, entry) in entries.enumerated() {
            let row = BreadcrumbDropRow(entry: entry, font: font, iconSize: iconSize, icon: icon(entry.location))
            row.frame = NSRect(x: 0, y: CGFloat(index) * rowHeight, width: width, height: rowHeight)
            row.autoresizingMask = [.width]
            document.addSubview(row)
            rows.append(row)
        }
        surface.cornerRadius = 8
        surface.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let root = NSView(frame: surface.frame)
        root.addSubview(surface)
        let listFrame = surface.bounds.insetBy(dx: 0, dy: BreadcrumbDropRow.verticalPadding)
        if documentHeight > listFrame.height {
            // Long lists scroll (the wheel works during a drag).
            scrollView.frame = listFrame
            scrollView.autoresizingMask = [.width, .height]
            scrollView.drawsBackground = false
            scrollView.hasVerticalScroller = true
            scrollView.autohidesScrollers = true
            scrollView.documentView = document
            scrollView.contentView.scroll(to: .zero)
            root.addSubview(scrollView)
        } else {
            document.frame = listFrame
            root.addSubview(document)
        }
        contentView = root
        setContentSize(surface.frame.size)
        setAccessibilityRole(.menu)
        setAccessibilityLabel(loc("address.dropPanel.label"))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Places the panel below a view (the chevron) in screen coordinates, kept on its screen.
    func place(below view: NSView) {
        guard let window = view.window else { return }
        let anchor = window.convertToScreen(view.convert(view.bounds, to: nil))
        var origin = NSPoint(x: anchor.minX, y: anchor.minY - 4 - frame.height)
        if let visible = window.screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX), visible.maxX - frame.width)
            if origin.y < visible.minY { origin.y = anchor.maxY + 4 }
        }
        setFrameOrigin(origin)
    }
}

/// The flipped document view of the drop panel's rows.
@MainActor
private final class FlippedDocumentView: NSView {
    nonisolated override var isFlipped: Bool { true }
}

/// A row of ``BreadcrumbDropPanel``: an icon and a title, highlighted like a menu item while a
/// drag hovers it; the bar decides the operation and performs the drop.
@MainActor
final class BreadcrumbDropRow: NSView {
    /// The text starts here (after the icon) at 100 %.
    static let textInset: CGFloat = 36

    /// Where the text starts after an icon of `iconSize`.
    static func textInset(iconSize: CGFloat) -> CGFloat { 14 + iconSize + 6 }
    /// The padding above the first and below the last row.
    static let verticalPadding: CGFloat = 5

    let entry: BreadcrumbDropPanel.Entry
    let font: NSFont
    /// The icon's edge (16 pt at 100 %).
    let iconSize: CGFloat
    let icon: NSImage?
    weak var bar: BreadcrumbBarView?
    /// Whether a drag hovers the row (and it accepts the drop).
    var isDropTarget = false { didSet { if isDropTarget != oldValue { needsDisplay = true } } }

    init(entry: BreadcrumbDropPanel.Entry, font: NSFont, iconSize: CGFloat = 16, icon: NSImage?) {
        self.entry = entry
        self.font = font
        self.iconSize = iconSize
        self.icon = icon
        super.init(frame: .zero)
        registerForDraggedTypes(ChromeDropSupport.registeredTypes)
        setAccessibilityElement(true)
        setAccessibilityRole(.menuItem)
        setAccessibilityLabel(entry.title)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    nonisolated override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let isRTL = userInterfaceLayoutDirection == .rightToLeft
        if isDropTarget {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 0), xRadius: 4, yRadius: 4).fill()
        }
        let iconX = isRTL ? bounds.maxX - 14 - iconSize : 14
        icon?.draw(in: NSRect(x: iconX, y: (bounds.height - iconSize) / 2, width: iconSize, height: iconSize), from: .zero, operation: .sourceOver,
                   fraction: 1, respectFlipped: true, hints: nil)
        let color: NSColor = isDropTarget ? .alternateSelectedControlTextColor : .labelColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        paragraph.alignment = isRTL ? .right : .left
        let height = ceil(font.ascender - font.descender + font.leading)
        let inset = Self.textInset(iconSize: iconSize)
        let textRect = NSRect(x: isRTL ? 8 : inset, y: (bounds.height - height) / 2, width: max(bounds.width - inset - 8, 0), height: height)
        (entry.title as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                       attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    }

    // MARK: Drops

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        bar?.dropRowDragEntered(self, info: sender) ?? []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        bar?.dropRowDragUpdated(self, info: sender) ?? []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        bar?.dropRowDragExited(self)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        bar?.dropRowPerformDrop(self, info: sender) ?? false
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        bar?.dropDragEnded()
    }
}
