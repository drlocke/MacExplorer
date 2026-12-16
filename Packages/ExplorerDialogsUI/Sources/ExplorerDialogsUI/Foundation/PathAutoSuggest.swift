import AppKit
import ExplorerDesign
import ExplorerModel
import Foundation

/// The address-bar style AutoSuggest list under a path field of a sheet (the New Alias
/// wizard's location field, NAV-060 rules): the folders (and files) whose names start with the
/// typed last component. ↓/↑ choose a row and put its text into the field, ⇥ completes, a
/// click on a row completes it.
///
/// The owner forwards `controlTextDidChange` to ``textDidChange()`` and the field's command
/// selectors to ``handle(_:)``, and re-sizes its window in ``onVisibilityChange``.
@MainActor
public final class PathAutoSuggest: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// The field the suggestions complete.
    public let field: NSTextField
    /// The list.
    public let tableView = NSTableView()
    /// The list's scroll view (hidden while there is nothing to suggest).
    public let scrollView = NSScrollView()
    /// The rows for the field's text.
    public private(set) var suggestions: [GoToFolderSuggestion] = []
    /// Whether files are suggested besides folders.
    public var includesFiles: Bool
    /// Called after the list was shown or hidden.
    public var onVisibilityChange: (() -> Void)?
    /// Announces the number of suggestions.
    public var announce: (String) -> Void = { _ in }
    private let completion: () -> GoToFolderCompletion?
    private var task: Task<Void, Never>?
    private var isApplying = false

    /// A list for `field`, `width` wide; `completion` makes the completion source for each
    /// refresh (its base folder can change; `nil` suggests nothing).
    public init(field: NSTextField, width: CGFloat, includesFiles: Bool, completion: @escaping () -> GoToFolderCompletion?) {
        self.field = field
        self.includesFiles = includesFiles
        self.completion = completion
        super.init()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("suggestion"))
        column.width = width - 24
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 20
        tableView.style = .plain
        tableView.setAccessibleName(loc("folderPicker.suggestionsLabel"))
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked(_:))
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.widthAnchor.constraint(equalToConstant: width).isActive = true
        scrollView.heightAnchor.constraint(equalToConstant: 104).isActive = true
        scrollView.isHidden = true
    }

    isolated deinit {
        task?.cancel()
    }

    /// The field's text changed: refreshes the list shortly after typing pauses.
    public func textDidChange() {
        guard !isApplying else { return }
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    /// Recomputes the rows for the field's text.
    public func refresh() async {
        let text = field.currentEditor()?.string ?? field.stringValue
        let source = text.trimmingCharacters(in: .whitespaces).isEmpty || Self.looksLikeURL(text) ? nil : completion()
        let rows = await source?.suggestions(for: text) ?? []
        guard text == (field.currentEditor()?.string ?? field.stringValue) else { return }
        suggestions = rows.filter { $0.kind != .history && (includesFiles || $0.kind == .folder) }
        tableView.reloadData()
        tableView.deselectAll(nil)
        setVisible(!suggestions.isEmpty)
        if !suggestions.isEmpty { announce(loc("accessibility.goToFolder.suggestions \(suggestions.count)")) }
    }

    /// Hides the list (the field's text was committed).
    public func hide() {
        task?.cancel()
        suggestions = []
        tableView.reloadData()
        setVisible(false)
    }

    /// Handles ↓, ↑ and ⇥ of the field; returns whether the key was used.
    public func handle(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            guard !suggestions.isEmpty else { return false }
            move(by: 1)
            return true
        case #selector(NSResponder.moveUp(_:)):
            guard !suggestions.isEmpty else { return false }
            move(by: -1)
            return true
        case #selector(NSResponder.insertTab(_:)):
            return complete()
        default:
            return false
        }
    }

    /// Selects the next/previous row and puts its text into the field.
    public func move(by delta: Int) {
        guard !suggestions.isEmpty else { return }
        let current = tableView.selectedRow
        let next = current < 0 ? (delta > 0 ? 0 : suggestions.count - 1) : min(max(current + delta, 0), suggestions.count - 1)
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
        apply(suggestions[next])
    }

    /// Completes the selected (or first) row; returns whether something was completed.
    @discardableResult
    public func complete() -> Bool {
        let index = tableView.selectedRow >= 0 ? tableView.selectedRow : 0
        guard suggestions.indices.contains(index) else { return false }
        apply(suggestions[index])
        Task { await refresh() }
        return true
    }

    /// Whether `text` is a URL with a scheme (no completion for addresses).
    nonisolated static func looksLikeURL(_ text: String) -> Bool {
        text.range(of: #"^[A-Za-z][A-Za-z0-9+.\-]*:"#, options: .regularExpression) != nil && !text.hasPrefix("/")
    }

    private func apply(_ suggestion: GoToFolderSuggestion) {
        isApplying = true
        field.stringValue = suggestion.insertionText
        if let editor = field.currentEditor() {
            editor.string = suggestion.insertionText
            editor.selectedRange = NSRange(location: (suggestion.insertionText as NSString).length, length: 0)
        }
        isApplying = false
    }

    private func setVisible(_ visible: Bool) {
        guard scrollView.isHidden == visible else { return }
        scrollView.isHidden = !visible
        onVisibilityChange?()
    }

    @objc private func rowClicked(_ sender: Any?) {
        guard suggestions.indices.contains(tableView.clickedRow) else { return }
        apply(suggestions[tableView.clickedRow])
        Task { await refresh() }
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { suggestions.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard suggestions.indices.contains(row) else { return nil }
        let suggestion = suggestions[row]
        let cell = NSTableCellView()
        let image = NSImageView(image: SymbolCatalog.image(suggestion.kind == .file ? "doc" : "folder", accessibilityDescription: nil))
        image.translatesAutoresizingMaskIntoConstraints = false
        image.hideFromAccessibility()
        let text = NSTextField(labelWithString: suggestion.title)
        text.lineBreakMode = .byTruncatingMiddle
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(image)
        cell.addSubview(text)
        cell.imageView = image
        cell.textField = text
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            text.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        cell.toolTip = suggestion.detail
        cell.setAccessibleName(suggestion.title)
        cell.setAccessibilityHelp(suggestion.detail)
        return cell
    }
}
