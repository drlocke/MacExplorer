import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The texts of the copy preview (CMP-008).
nonisolated struct ComparisonCopyContent {
    /// One item of the list.
    struct Row: Hashable {
        var path: String
        var size: String
        var action: String
        /// A newer file is replaced: shown in red.
        var isRisky: Bool
        var symbolName: String
        /// Whole sentence for VoiceOver.
        var spoken: String { [path, action, size].filter { !$0.isEmpty }.joined(separator: ", ") }
    }

    var title: String
    var from: String
    var to: String
    var size: String
    var rows: [Row]
    var summary: String
    /// Items left out, and why.
    var note: String?

    init(_ request: ComparisonCopyRequest, home: URL, formatter: DialogFormatter) {
        let plan = request.plan
        let count = Int64(plan.totalCount)
        title = plan.target == .left ? loc("comparisonCopy.title.left \(count)") : loc("comparisonCopy.title.right \(count)")
        let paths = PropertyValueContext(homeDirectory: home)
        func path(_ url: URL) -> String {
            let text = url.path(percentEncoded: false)
            return paths.abbreviatingHome(text.count > 1 && text.hasSuffix("/") ? String(text.dropLast()) : text)
        }
        from = path(request.source)
        to = path(request.target)
        size = formatter.size(plan.totalSize)
        rows = plan.items.map { item in
            let action = switch item.action {
            case .create: item.isFolder ? loc("comparisonCopy.action.createFolder \(Int64(item.itemCount - 1))") : loc("comparisonCopy.action.create")
            case .replaceOlder: loc("comparisonCopy.action.replaceOlder")
            case .replace: loc("comparisonCopy.action.replace")
            case .replaceNewer: loc("comparisonCopy.action.replaceNewer")
            }
            let name = item.sourcePath.isEmpty ? FileNameCodec.displayName(of: request.source)
                : item.sourcePath.split(separator: "/").map { FileNameCodec.display(fromPOSIX: String($0)) }.joined(separator: "/")
            return Row(path: name, size: formatter.size(item.size), action: action, isRisky: item.action == .replaceNewer,
                       symbolName: item.isFolder ? "folder" : "doc")
        }
        let created = Int64(plan.createdCount), replaced = Int64(plan.replacedCount)
        summary = switch (created > 0, replaced > 0) {
        case (_, false): loc("comparisonCopy.summary.new \(created)")
        case (false, true): loc("comparisonCopy.summary.replaced \(replaced)")
        case (true, true): loc("comparisonCopy.summary.newAndReplaced \(created) \(replaced)")
        }
        var notes: [String] = []
        if !plan.kindMismatches.isEmpty { notes.append(loc("comparisonCopy.note.kind \(Int64(plan.kindMismatches.count))")) }
        if !plan.unreadable.isEmpty { notes.append(loc("comparisonCopy.note.unreadable \(Int64(plan.unreadable.count))")) }
        note = notes.isEmpty ? nil : notes.joined(separator: " ")
    }
}

/// "Copy 5 items to the right?": from, to and size, every item with what happens to it, and what
/// becomes of replaced files. Copy is the default button; ⎋ and ⌘. cancel.
final class ComparisonCopySheet: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let content: ComparisonCopyContent
    let window: DialogWindow
    let copyButton: DialogButton
    let cancelButton: DialogButton
    let tableView = NSTableView()
    private var session: DialogSession<Bool>?

    static let width: CGFloat = 520
    private static let sizeWidth: CGFloat = 76
    private static let actionWidth: CGFloat = 170
    private static let rowHeight: CGFloat = 22

    init(content: ComparisonCopyContent) {
        self.content = content
        copyButton = DialogButton(spec: DialogButtonSpec(id: "copy", title: loc("comparisonCopy.copy"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("comparisonCopy.cancel"), role: .cancel), target: nil, action: nil)
        for (identifier, width) in [("path", Self.width - Self.sizeWidth - Self.actionWidth - 40), ("size", Self.sizeWidth), ("action", Self.actionWidth)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.width = width
            tableView.addTableColumn(column)
        }
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.headerView = nil
        tableView.rowHeight = Self.rowHeight
        tableView.style = .plain
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.selectionHighlightStyle = .none
        tableView.setAccessibilityIdentifier("comparisonCopy.list")
        tableView.setAccessibilityLabel(loc("comparisonCopy.list"))
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scroll.widthAnchor.constraint(equalToConstant: Self.width),
            scroll.heightAnchor.constraint(equalToConstant: min(CGFloat(max(content.rows.count, 2)) * (Self.rowHeight + 2) + 4, 240)),
        ])
        var facts: [NSView] = []
        for (label, value) in [(loc("comparisonCopy.from"), content.from), (loc("comparisonCopy.to"), content.to), (loc("comparisonCopy.size"), content.size)] {
            let title = FormGridView.label(label)
            title.translatesAutoresizingMaskIntoConstraints = false
            title.widthAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
            let field = NSTextField(labelWithString: value)
            field.lineBreakMode = .byTruncatingMiddle
            field.toolTip = value
            field.setAccessibilityLabel(label)
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            field.translatesAutoresizingMaskIntoConstraints = false
            field.widthAnchor.constraint(lessThanOrEqualToConstant: Self.width - 80).isActive = true
            facts.append(FormGridView.row([title, field]))
        }
        var views: [NSView] = [FormGridView.heading(content.title), FormGridView.column(facts, spacing: 3), scroll,
                               FormGridView.note(content.summary, width: Self.width)]
        if let note = content.note { views.append(FormGridView.note(note, width: Self.width)) }
        views.append(SheetBuilder.buttonRow([cancelButton, copyButton], width: Self.width))
        window = SheetBuilder.window(content: SheetBuilder.content(views), title: content.title, cancelButton: cancelButton, initialFirstResponder: copyButton)
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.reloadData()
        copyButton.target = self
        copyButton.action = #selector(copyPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
    }

    /// Shows the sheet; `true` = Copy.
    func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> Bool {
        let session = DialogSession<Bool>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.copyButton)
        }
        return await session.run(cancelResult: false)
    }

    @objc private func copyPressed(_ sender: Any?) { session?.finish(true) }
    @objc private func cancelPressed(_ sender: Any?) { session?.finish(false) }

    func numberOfRows(in tableView: NSTableView) -> Int { content.rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = content.rows[row]
        let cell = NSTableCellView()
        let field = NSTextField(labelWithString: "")
        field.lineBreakMode = .byTruncatingMiddle
        field.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(field)
        cell.textField = field
        var leading = cell.leadingAnchor
        var inset: CGFloat = 4
        switch tableColumn?.identifier.rawValue {
        case "path":
            let icon = NSImageView(image: SymbolCatalog.image(item.symbolName, accessibilityDescription: nil, pointSize: 12))
            icon.contentTintColor = .secondaryLabelColor
            icon.hideFromAccessibility()
            icon.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(icon)
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4), icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 16),
            ])
            leading = icon.trailingAnchor
            inset = 5
            field.stringValue = item.path
            field.toolTip = item.path
            // The first cell reads the whole row.
            field.setAccessibilityLabel(item.spoken)
        case "size":
            field.stringValue = item.size
            field.alignment = .right
            field.textColor = .secondaryLabelColor
            field.hideFromAccessibility()
        default:
            field.stringValue = item.action
            field.toolTip = item.action
            field.lineBreakMode = .byTruncatingTail
            field.textColor = item.isRisky ? .systemRed : .labelColor
            field.hideFromAccessibility()
        }
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leading, constant: inset), field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
