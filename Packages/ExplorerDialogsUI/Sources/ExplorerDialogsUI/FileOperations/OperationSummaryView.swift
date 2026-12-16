import AppKit
import ExplorerDesign
import Foundation
import UniformTypeIdentifiers

/// Chooses where Save Report… writes (`NSSavePanel` in production; tests return a temporary
/// file).
@MainActor
public protocol ReportDestinationChoosing: AnyObject {
    /// Asks for a file for a report named `suggestedName`; `nil` = cancelled.
    func chooseReportDestination(suggestedName: String, for window: NSWindow?) async -> URL?
}

/// The production chooser: a save panel as a sheet on the File Operations window with CSV and
/// plain text.
public final class SavePanelReportDestination: ReportDestinationChoosing {
    /// A chooser.
    public init() {}

    public func chooseReportDestination(suggestedName: String, for window: NSWindow?) async -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        let response: NSApplication.ModalResponse
        if let window {
            response = await panel.beginSheetModal(for: window)
        } else {
            response = panel.runModal()
        }
        return response == .OK ? panel.url : nil
    }
}

/// The summary block of a finished row (OPS-G034): the count, a table Name · Folder · Reason
/// (⌘C copies the selected rows), the notes and the buttons Show in MacExplorer, Copy List, Save
/// Report… and Open Disk Utility. Items that could not be uploaded after the job (OPS-G025)
/// are listed behind [Show List] / [Hide List].
public final class OperationSummaryView: NSView {
    /// The summary.
    public private(set) var summary: OperationSummary
    /// "2 items couldn't be copied".
    public let titleLabel = NSTextField(labelWithString: "")
    /// The table (only when there are entries).
    public let tableView = SummaryTableView()
    /// The notes.
    public let notesLabel = NSTextField(wrappingLabelWithString: "")
    /// "Show in MacExplorer" (only when the app can show items).
    public let showButton: NSButton
    /// "Copy List".
    public let copyButton: NSButton
    /// "Save Report…".
    public let saveButton: NSButton
    /// "Open Disk Utility" (media errors).
    public let diskUtilityButton: NSButton
    /// "Select “IMG” and click First Aid."
    public let firstAidLabel = NSTextField(wrappingLabelWithString: "")
    /// [Show List] / [Hide List] of the items that could not be uploaded (OPS-G025).
    public let listButton: NSButton
    /// Whether the list of an upload report is shown (the table of other summaries always is).
    public private(set) var isListShown = false
    /// Actions of the buttons (installed by the row).
    public var onShow: (() -> Void)?
    public var onCopy: ((IndexSet?) -> Void)?
    public var onSave: (() -> Void)?
    public var onDiskUtility: (() -> Void)?
    private let scroll = NSScrollView()
    private let warning = NSImageView()

    /// The visible table rows at most (the table scrolls beyond).
    public static let visibleRows = 5

    /// A view for `summary`; `canShowItems` shows "Show in MacExplorer".
    public init(summary: OperationSummary, canShowItems: Bool) {
        self.summary = summary
        showButton = NSButton(title: loc("ops.summary.show"), target: nil, action: nil)
        copyButton = NSButton(title: loc("ops.summary.copyList"), target: nil, action: nil)
        saveButton = NSButton(title: loc("ops.summary.saveReport"), target: nil, action: nil)
        diskUtilityButton = NSButton(title: loc("ops.summary.openDiskUtility"), target: nil, action: nil)
        listButton = NSButton(title: loc("ops.summary.showList"), target: nil, action: nil)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        listButton.setAccessibilityIdentifier("fileOperations.summary.showList")
        for button in [listButton, showButton, copyButton, saveButton, diskUtilityButton] {
            button.bezelStyle = .push
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            button.target = self
        }
        showButton.action = #selector(showPressed(_:))
        copyButton.action = #selector(copyPressed(_:))
        saveButton.action = #selector(savePressed(_:))
        diskUtilityButton.action = #selector(diskUtilityPressed(_:))
        listButton.action = #selector(listPressed(_:))
        showButton.isHidden = !canShowItems

        warning.image = SymbolCatalog.image(.warning, accessibilityDescription: loc("accessibility.fileOperations.warning"), pointSize: 12)
        warning.contentTintColor = .systemYellow
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let titleRow = NSStackView(views: [warning, titleLabel])
        titleRow.orientation = .horizontal
        titleRow.spacing = 4

        let columns: [(String, String, CGFloat)] = [
            ("name", loc("ops.summary.column.name"), 150),
            ("folder", loc("ops.summary.column.folder"), 110),
            ("reason", loc("ops.summary.column.reason"), 200),
        ]
        for (identifier, title, width) in columns {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = width
            column.minWidth = 60
            tableView.addTableColumn(column)
        }
        tableView.style = .plain
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = true
        tableView.rowHeight = 18
        tableView.dataSource = self
        tableView.delegate = self
        tableView.summaryView = self
        tableView.setAccessibleName(loc("accessibility.fileOperations.summaryTable"))
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let tableHeight = CGFloat(min(max(summary.entries.count, 1), Self.visibleRows)) * 18 + 24
        scroll.heightAnchor.constraint(equalToConstant: tableHeight).isActive = true

        notesLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        notesLabel.textColor = .secondaryLabelColor
        firstAidLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        firstAidLabel.textColor = .secondaryLabelColor

        let buttons = NSStackView(views: [listButton, showButton, copyButton, saveButton, diskUtilityButton])
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.spacing
        let stack = NSStackView(views: [titleRow, scroll, notesLabel, firstAidLabel, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        show(summary)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows a summary.
    public func show(_ summary: OperationSummary) {
        let changed = summary != self.summary
        self.summary = summary
        titleLabel.stringValue = summary.title ?? ""
        titleLabel.superview?.isHidden = summary.title == nil
        listButton.isHidden = !summary.listsUploadFailuresOnly
        listButton.title = isListShown ? loc("ops.summary.hideList") : loc("ops.summary.showList")
        scroll.isHidden = summary.entries.isEmpty || (summary.listsUploadFailuresOnly && !isListShown)
        notesLabel.stringValue = summary.notes.joined(separator: "\n")
        notesLabel.isHidden = summary.notes.isEmpty
        let volume = summary.mediaVolumeName
        firstAidLabel.stringValue = volume.map { loc("ops.summary.firstAid \($0)") } ?? ""
        firstAidLabel.isHidden = !summary.offersDiskUtility || volume == nil
        diskUtilityButton.isHidden = !summary.offersDiskUtility
        saveButton.isHidden = summary.isEmpty
        copyButton.isHidden = summary.isEmpty
        setAccessibleName(summary.title ?? summary.notes.first)
        if changed { tableView.reloadData() }
    }

    /// [Show List] / [Hide List]: shows or hides the items that could not be uploaded.
    public func toggleList() {
        isListShown.toggle()
        listButton.title = isListShown ? loc("ops.summary.hideList") : loc("ops.summary.showList")
        scroll.isHidden = summary.entries.isEmpty || (summary.listsUploadFailuresOnly && !isListShown)
        if isListShown { tableView.reloadData() }
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    /// Whether the table is visible.
    public var isTableVisible: Bool { !scroll.isHidden }

    @objc private func listPressed(_ sender: Any?) { toggleList() }
    @objc private func showPressed(_ sender: Any?) { onShow?() }
    @objc private func copyPressed(_ sender: Any?) { onCopy?(nil) }
    @objc private func savePressed(_ sender: Any?) { onSave?() }
    @objc private func diskUtilityPressed(_ sender: Any?) { onDiskUtility?() }

    /// ⌘C in the table copies the selected rows.
    func copySelectedRows() {
        let selection = tableView.selectedRowIndexes
        onCopy?(selection.isEmpty ? nil : selection)
    }
}

extension OperationSummaryView: NSTableViewDataSource, NSTableViewDelegate {
    public func numberOfRows(in tableView: NSTableView) -> Int { summary.entries.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("summary." + column.identifier.rawValue)
        let field = (tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField) ?? {
            let label = NSTextField(labelWithString: "")
            label.identifier = identifier
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.lineBreakMode = .byTruncatingMiddle
            return label
        }()
        let entry = summary.entries[row]
        switch column.identifier.rawValue {
        case "name": field.stringValue = entry.name
        case "folder": field.stringValue = entry.folder
        default: field.stringValue = entry.reason
        }
        field.toolTip = column.identifier.rawValue == "name" ? entry.path : field.stringValue
        return field
    }
}

/// The table of a summary: ⌘C copies the selected rows (OPS-G034).
public final class SummaryTableView: NSTableView {
    weak var summaryView: OperationSummaryView?

    @objc public func copy(_ sender: Any?) {
        summaryView?.copySelectedRows()
    }

    public override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) { return numberOfRows > 0 }
        return super.validateUserInterfaceItem(item)
    }
}
