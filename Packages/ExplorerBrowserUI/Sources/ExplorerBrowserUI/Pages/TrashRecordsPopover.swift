import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The read-only list behind [Show] of a disconnected drive's Trash footer (DEVICES-G8): the
/// ledger records of the drive (Name, Original Location, Date Deleted) drawn dimmed, and a
/// disabled Restore whose tooltip says "Connect “KINGSTON” to restore these items."
@MainActor
final class TrashRecordsPopover: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// The drive.
    let volume: DisconnectedTrashVolume
    private unowned let context: BrowserContext
    private let popover = NSPopover()
    /// The table (tests).
    private(set) var tableView = NSTableView()
    /// The disabled Restore button (tests).
    private(set) var restoreButton = NSButton()

    /// The columns.
    static let columns: [PropertyKey] = [.name, .originalLocation, .dateDeleted]

    init(volume: DisconnectedTrashVolume, context: BrowserContext) {
        self.volume = volume
        self.context = context
        super.init()
        popover.behavior = .transient
        popover.contentViewController = makeContent()
    }

    /// Whether the popover is shown.
    var isShown: Bool { popover.isShown }

    /// Shows the popover below a view rectangle.
    func show(relativeTo rect: NSRect, of view: NSView) {
        guard view.window != nil else { return }
        popover.show(relativeTo: rect, of: view, preferredEdge: .minY)
    }

    /// Closes it.
    func close() {
        popover.close()
    }

    /// The size of the content at 100 % (it grows with the text size).
    static let baseSize = NSSize(width: 560, height: 280)

    /// The title label (tests).
    private(set) var titleLabel = NSTextField()
    /// The hint beside Restore (tests).
    private(set) var hintLabel = NSTextField()

    /// The content view (tests).
    var contentView: NSView? { popover.contentViewController?.view }

    /// Builds the content at the app's text size (A11Y-G081, A11Y-G083): every height derives
    /// from the line heights, the width and the columns grow with the text, Restore takes the
    /// control size that holds its title, and the hint wraps to two lines before it truncates.
    private func makeContent() -> NSViewController {
        let typography = context.environment.typography
        let scale = max(1, CGFloat(typography.scale))
        let controller = NSViewController()
        let width = (Self.baseSize.width * scale).rounded()
        let margin: CGFloat = 16
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: Self.baseSize.height))

        restoreButton = NSButton(title: CommandCatalog.title(of: .trashRestore), target: nil, action: nil)
        restoreButton.bezelStyle = .push
        ButtonTextFitting.fit(restoreButton, font: typography.font(.body), designSize: .regular)
        restoreButton.isEnabled = false
        restoreButton.toolTip = volume.restoreDisabledToolTip
        restoreButton.setAccessibilityHelp(volume.restoreDisabledToolTip)
        let buttonSize = NSSize(width: ceil(restoreButton.intrinsicContentSize.width), height: ceil(restoreButton.intrinsicContentSize.height))

        hintLabel = NSTextField(wrappingLabelWithString: volume.restoreDisabledToolTip)
        hintLabel.font = typography.font(.secondary)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.maximumNumberOfLines = 2
        hintLabel.lineBreakMode = .byWordWrapping
        hintLabel.cell?.truncatesLastVisibleLine = true
        hintLabel.toolTip = volume.restoreDisabledToolTip
        let hintWidth = max(0, width - 2 * margin - buttonSize.width - 12)
        let hintLine = ceil(Typography.lineHeight(of: typography.font(.secondary)))
        let hintHeight = min(InfoBarView.wrappedHeight(of: volume.restoreDisabledToolTip, font: typography.font(.secondary), width: hintWidth), 2 * hintLine)
        let bottomRow = max(buttonSize.height, hintHeight)
        restoreButton.frame = NSRect(x: width - margin - buttonSize.width, y: 12 + ((bottomRow - buttonSize.height) / 2).rounded(),
                                     width: buttonSize.width, height: buttonSize.height)
        hintLabel.frame = NSRect(x: margin, y: 12 + ((bottomRow - hintHeight) / 2).rounded(), width: hintWidth, height: hintHeight)

        let scrollY = 12 + bottomRow + 12
        let scroll = NSScrollView(frame: NSRect(x: margin, y: scrollY, width: width - 2 * margin, height: (184 * scale).rounded()))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let titleContext: PropertyTitleContext = .trash
        let headerFont = DetailsViewController.headerFont(typography)
        for (index, key) in Self.columns.enumerated() {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key.rawValue))
            let title = PropertyCatalog.descriptor(for: key)?.title(in: titleContext) ?? key.rawValue
            // Header titles at the text size, ending with "…" in a narrow column.
            let header = DetailsHeaderCell(textCell: title)
            header.titleFontSize = headerFont.pointSize
            header.key = key
            column.headerCell = header
            column.title = title
            column.headerToolTip = title
            column.width = ((index == 1 ? 220 : 150) * scale).rounded()
            column.isEditable = false
            tableView.addTableColumn(column)
        }
        tableView.rowHeight = max(tableView.rowHeight, ceil(Typography.lineHeight(of: typography.font(.body))) + 4)
        if let headerView = tableView.headerView {
            headerView.frame.size.height = max(headerView.frame.height, DetailsViewController.headerHeight(for: headerFont))
        }
        tableView.dataSource = self
        tableView.delegate = self
        tableView.allowsMultipleSelection = false
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.setAccessibilityLabel(volume.note)
        scroll.documentView = tableView

        titleLabel = NSTextField(labelWithString: volume.note)
        titleLabel.font = typography.font(.headline)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.toolTip = volume.note
        let titleHeight = ceil(Typography.lineHeight(of: typography.font(.headline))) + 2
        titleLabel.frame = NSRect(x: margin, y: scroll.frame.maxY + 8, width: width - 2 * margin, height: titleHeight)

        root.setFrameSize(NSSize(width: width, height: titleLabel.frame.maxY + 16))
        for view in [titleLabel, scroll, restoreButton, hintLabel] as [NSView] { root.addSubview(view) }
        controller.view = root
        return controller
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { volume.records.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, volume.records.indices.contains(row) else { return nil }
        let text = Self.text(of: PropertyKey(rawValue: tableColumn.identifier.rawValue), record: volume.records[row], context: context)
        let label = NSTextField(labelWithString: text)
        label.font = context.environment.typography.font(.body)
        label.lineBreakMode = .byTruncatingMiddle
        // The items are not reachable: dimmed like hidden items (VIEW-140).
        label.textColor = .tertiaryLabelColor
        label.toolTip = text
        return label
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    /// The text of a record's column.
    static func text(of key: PropertyKey, record: TrashRecord, context: BrowserContext) -> String {
        switch key {
        case .name:
            return FileNameCodec.display(fromPOSIX: record.originalName)
        case .originalLocation:
            let parent = (record.originalPath as NSString).deletingLastPathComponent
            return parent.isEmpty ? "/" : "/" + parent
        case .dateDeleted:
            return context.valueFormatter.string(for: .date(record.dateDeleted), key: .dateDeleted, surface: .column, context: context.valueContext)
        default:
            return ""
        }
    }
}
