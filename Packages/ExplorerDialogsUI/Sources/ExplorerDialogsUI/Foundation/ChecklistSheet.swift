import AppKit
import ExplorerDesign
import Foundation

/// What a checklist sheet shows (the Finder favorites import, MAC-G030/MAC-G031): a bold title,
/// a message, titled groups of check boxes and [Cancel] [Confirm]. The app builds it from
/// ExplorerCommands' `ChecklistRequest`.
public nonisolated struct ChecklistSheetContent: Hashable, Sendable {
    /// One check box.
    public struct Row: Hashable, Sendable, Identifiable {
        /// The identifier returned when the row is checked.
        public var id: String
        /// The title ("Programme").
        public var title: String
        /// A second line (a path, a URL), also the check box's help text.
        public var detail: String?
        /// The SF Symbol shown before the title.
        public var symbolName: String?
        /// Whether the row starts checked.
        public var isChecked: Bool

        /// A row.
        public init(id: String, title: String, detail: String? = nil, symbolName: String? = nil, isChecked: Bool = true) {
            self.id = id
            self.title = title
            self.detail = detail
            self.symbolName = symbolName
            self.isChecked = isChecked
        }
    }

    /// A titled group of rows ("Favorites", "Locations").
    public struct Group: Hashable, Sendable, Identifiable {
        /// The identifier.
        public var id: String
        /// The heading.
        public var title: String
        /// The rows in order.
        public var rows: [Row]

        /// A group.
        public init(id: String, title: String, rows: [Row]) {
            self.id = id
            self.title = title
            self.rows = rows
        }
    }

    /// The bold first line ("Bring your Finder favorites?").
    public var title: String
    /// The text below it.
    public var message: String?
    /// The groups in order (empty groups are not shown).
    public var groups: [Group]
    /// The confirming button ("Import").
    public var confirmTitle: String
    /// The cancelling button ("Skip" in the onboarding, "Cancel" otherwise).
    public var cancelTitle: String

    /// Content.
    public init(title: String, message: String?, groups: [Group], confirmTitle: String, cancelTitle: String) {
        self.title = title
        self.message = message
        self.groups = groups
        self.confirmTitle = confirmTitle
        self.cancelTitle = cancelTitle
    }

    /// Every row in order.
    public var rows: [Row] { groups.flatMap(\.rows) }
}

/// A sheet of grouped check boxes (MAC-G030, MAC-G031): each group has a heading (a VoiceOver
/// heading), each row a check box with an optional symbol and a detail line that is also its
/// help; long lists scroll. Space toggles the focused check box, ↩ confirms with the checked
/// rows, ⎋ and ⌘. cancel.
public final class ChecklistSheet: NSObject {
    /// The content.
    public let content: ChecklistSheetContent
    /// The window.
    public let window: DialogWindow
    /// The check boxes in row order.
    public let checkboxes: [NSButton]
    /// The group headings in order.
    public let groupHeadings: [NSTextField]
    /// The confirming button (default).
    public let confirmButton: DialogButton
    /// The cancelling button.
    public let cancelButton: DialogButton
    private let rowIDs: [String]
    private var session: DialogSession<Set<String>?>?

    /// The tallest the list gets before it scrolls.
    static let maximumListHeight: CGFloat = 340

    /// A sheet for `content`.
    public init(content: ChecklistSheetContent) {
        self.content = content
        let width: CGFloat = 420
        let groups = content.groups.filter { !$0.rows.isEmpty }
        var boxes: [NSButton] = []
        var ids: [String] = []
        var headings: [NSTextField] = []
        var listViews: [NSView] = []
        for group in groups {
            let heading = FormGridView.heading(group.title)
            heading.setAccessibilityIdentifier("checklist.group.\(group.id)")
            headings.append(heading)
            listViews.append(heading)
            for row in group.rows {
                let box = NSButton(checkboxWithTitle: row.title, target: nil, action: nil)
                box.state = row.isChecked ? .on : .off
                box.setAccessibilityIdentifier("checklist.row.\(row.id)")
                box.setAccessibleName(row.title)
                if let detail = row.detail {
                    box.toolTip = detail
                    box.setAccessibilityHelp(detail)
                }
                boxes.append(box)
                ids.append(row.id)
                var line: [NSView] = []
                if let symbol = row.symbolName {
                    let icon = NSImageView(image: SymbolCatalog.image(symbol, accessibilityDescription: nil, pointSize: 14))
                    icon.contentTintColor = .secondaryLabelColor
                    icon.hideFromAccessibility()
                    line.append(icon)
                }
                line.append(box)
                let titleRow = FormGridView.row(line, spacing: 6)
                titleRow.alignment = .centerY
                if let detail = row.detail {
                    let detailLabel = FormGridView.note(detail, width: width - 40)
                    detailLabel.lineBreakMode = .byTruncatingMiddle
                    detailLabel.hideFromAccessibility()
                    let column = FormGridView.column([titleRow, detailLabel], spacing: 1)
                    column.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 0)
                    listViews.append(column)
                } else {
                    let column = FormGridView.column([titleRow], spacing: 0)
                    column.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 0)
                    listViews.append(column)
                }
            }
        }
        checkboxes = boxes
        rowIDs = ids
        groupHeadings = headings
        confirmButton = DialogButton(spec: DialogButtonSpec(id: "confirm", title: content.confirmTitle, role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: content.cancelTitle, role: .cancel), target: nil, action: nil)

        let list = FormGridView.column(listViews, spacing: 6)
        list.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(list)
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            list.trailingAnchor.constraint(lessThanOrEqualTo: document.trailingAnchor),
            list.topAnchor.constraint(equalTo: document.topAnchor),
            list.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.documentView = document
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.setAccessibilityIdentifier("checklist.list")
        let listHeight = min(list.fittingSize.height, Self.maximumListHeight)
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalToConstant: width),
            scroll.heightAnchor.constraint(equalToConstant: max(listHeight, 1)),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
        ])

        let heading = FormGridView.heading(content.title)
        var views: [NSView] = [heading]
        if let message = content.message { views.append(FormGridView.note(message, width: width)) }
        views.append(scroll)
        views.append(SheetBuilder.buttonRow([cancelButton, confirmButton], width: width))
        let stack = SheetBuilder.content(views)
        window = SheetBuilder.window(content: stack, title: content.title, cancelButton: cancelButton, initialFirstResponder: boxes.first ?? confirmButton)
        super.init()
        confirmButton.target = self
        confirmButton.action = #selector(confirmPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// The identifiers of the checked rows.
    public var checkedIDs: Set<String> {
        Set(zip(rowIDs, checkboxes).filter { $0.1.state == .on }.map(\.0))
    }

    /// The check box of a row.
    public func checkbox(for id: String) -> NSButton? {
        rowIDs.firstIndex(of: id).map { checkboxes[$0] }
    }

    /// Shows the sheet; the checked row identifiers (possibly none), `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> Set<String>? {
        let session = DialogSession<Set<String>?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.checkboxes.first ?? self.confirmButton)
        }
        return await session.run(cancelResult: nil)
    }

    @objc private func confirmPressed(_ sender: Any?) {
        session?.finish(checkedIDs)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}
