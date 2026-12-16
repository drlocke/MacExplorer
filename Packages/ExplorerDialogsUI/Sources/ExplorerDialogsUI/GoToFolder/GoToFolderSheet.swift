import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// One suggestion of the Go to Folder sheet.
public struct GoToFolderSuggestion: Hashable, Sendable, Identifiable {
    /// What a row stands for.
    public enum Kind: Hashable, Sendable {
        /// A child folder of the typed folder.
        case folder
        /// A child file.
        case file
        /// A typed-path history entry (NAV-062).
        case history
    }

    /// The row kind.
    public var kind: Kind
    /// The shown name.
    public var title: String
    /// The dimmed detail (the full path or the history entry).
    public var detail: String
    /// The text a chosen row puts into the field.
    public var insertionText: String

    /// A suggestion.
    public init(kind: Kind, title: String, detail: String, insertionText: String) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.insertionText = insertionText
    }

    public var id: String { "\(kind)|\(insertionText)" }
}

/// Computes the suggestions of Go to Folder (D-35, NAV-060 rules): the children of the folder
/// typed so far whose names start with the partial last component (case- and
/// diacritic-insensitive, folders first), then matching typed-path history; with an empty
/// field the history. At most 12 rows. Folders that cannot be listed are skipped, so completion
/// never triggers a privacy prompt.
@MainActor
public final class GoToFolderCompletion {
    /// The most rows shown.
    public static let rowLimit = 12

    private let app: AppModel
    private let history: [String]
    private let baseFolder: URL?
    private var listings: [String: [AddressResolver.ProbedChild]] = [:]

    /// A completion for the sheet's request.
    public init(app: AppModel, history: [String], currentLocation: Location) {
        self.app = app
        self.history = history
        baseFolder = currentLocation.folderURL
    }

    /// The rows for `text`.
    public func suggestions(for text: String) async -> [GoToFolderSuggestion] {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return history.prefix(Self.rowLimit).map { GoToFolderSuggestion(kind: .history, title: $0, detail: "", insertionText: $0) }
        }
        var rows = await childRows(for: trimmed)
        let historyRows = history.filter { Self.hasPrefix($0, trimmed) && !NameValidator.isSameName($0, trimmed) }
            .map { GoToFolderSuggestion(kind: .history, title: $0, detail: "", insertionText: $0) }
        var seen = Set(rows.map(\.insertionText))
        for row in historyRows where seen.insert(row.insertionText).inserted { rows.append(row) }
        return Array(rows.prefix(Self.rowLimit))
    }

    /// The folder typed so far and the partial last component (`~`, variables and relative
    /// input resolved against the current folder).
    func split(_ text: String) -> (folder: String, typedFolder: String, partial: String)? {
        var expanded = AddressResolver.expandVariables(in: text, context: app.addressContext(for: nil)).text
        if expanded == "~" || expanded.hasPrefix("~/") {
            expanded = app.homeDirectory.dialogPath + expanded.dropFirst()
        } else if !expanded.hasPrefix("/") {
            guard let base = baseFolder?.dialogPath, !expanded.hasPrefix("~") else { return nil }
            expanded = (base == "/" ? "" : base) + "/" + expanded
        }
        guard let slash = expanded.lastIndex(of: "/") else { return nil }
        let folder = String(expanded[...slash])
        let partial = String(expanded[expanded.index(after: slash)...])
        let typedFolder = text.lastIndex(of: "/").map { String(text[...$0]) } ?? ""
        return (folder.count > 1 ? String(folder.dropLast()) : folder, typedFolder, partial)
    }

    private func childRows(for text: String) async -> [GoToFolderSuggestion] {
        guard let split = split(text) else { return [] }
        let folderURL = URL(filePath: split.folder, directoryHint: .isDirectory)
        let access = await app.services.folderAccess.accessClass(of: folderURL)
        guard access == nil || access?.canList == true else { return [] }
        let children: [AddressResolver.ProbedChild]
        if let cached = listings[split.folder] {
            children = cached
        } else {
            children = await app.services.addressProbe.children(of: folderURL)
            listings[split.folder] = children
        }
        let showsHidden = app.settings[AppSettings.Keys.viewShowHiddenItems] || split.partial.hasPrefix(".")
        let matches = children.filter { child in
            (showsHidden || !child.name.hasPrefix(".")) && (Self.hasPrefix(child.name, split.partial) || child.localizedName.map { Self.hasPrefix($0, split.partial) } == true)
        }
        let sorted = matches.sorted { lhs, rhs in
            if lhs.isFolder != rhs.isFolder { return lhs.isFolder }
            return (lhs.localizedName ?? lhs.name).localizedStandardCompare(rhs.localizedName ?? rhs.name) == .orderedAscending
        }
        return sorted.prefix(Self.rowLimit).map { child in
            let path = (split.folder == "/" ? "" : split.folder) + "/" + child.name
            return GoToFolderSuggestion(kind: child.isFolder ? .folder : .file, title: child.localizedName ?? FileNameCodec.display(child.name), detail: path,
                                        insertionText: split.typedFolder + child.name + (child.isFolder ? "/" : ""))
        }
    }

    /// A case- and diacritic-insensitive prefix test.
    static func hasPrefix(_ text: String, _ prefix: String) -> Bool {
        guard !prefix.isEmpty else { return true }
        return text.range(of: prefix, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
    }
}

/// The Finder-style Go to Folder sheet (D-35, NAV-030): one path field with completion and the
/// typed-path history below it. ↩ goes (the command resolves the text with `AddressResolver`
/// and records it in the history), ⎋ cancels, ↓/↑ move through the suggestions and put their
/// text into the field, ⇥ completes the selected suggestion.
public final class GoToFolderSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    /// Refusals and announcements (A11Y-G020, A11Y-G121; set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The window.
    public let window: DialogWindow
    /// The path field.
    public let field = NSTextField()
    /// The suggestion list.
    public let tableView = NSTableView()
    /// [Go].
    public let goButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    /// The completion engine.
    public let completion: GoToFolderCompletion
    /// The rows shown.
    public private(set) var suggestions: [GoToFolderSuggestion] = []
    private var session: DialogSession<String?>?
    private var updateTask: Task<Void, Never>?
    private var isApplyingSuggestion = false

    /// A sheet for `request`.
    public init(request: GoToFolderRequest, app: AppModel) {
        completion = GoToFolderCompletion(app: app, history: request.history, currentLocation: request.currentLocation)
        goButton = DialogButton(spec: DialogButtonSpec(id: "go", title: loc("goToFolder.go"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let width: CGFloat = 460
        let cell = FileNameTextFieldCell(textCell: request.initialText)
        cell.isEditable = true
        cell.isBezeled = true
        cell.isScrollable = true
        cell.wraps = false
        cell.inputPolicy = .path
        field.cell = cell
        field.stringValue = request.initialText
        field.bezelStyle = .roundedBezel
        field.placeholderString = loc("goToFolder.placeholder")
        field.setAccessibleName(loc("goToFolder.fieldLabel"))
        field.setAccessibilityIdentifier("goToFolder.field")
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("suggestion"))
        column.width = width - 20
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 34
        tableView.style = .inset
        tableView.refusesFirstResponder = true
        tableView.setAccessibleName(loc("goToFolder.listLabel"))
        tableView.setAccessibilityIdentifier("goToFolder.list")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 220).isActive = true
        let icon = NSImageView(image: SymbolCatalog.image("folder", accessibilityDescription: nil, pointSize: 16))
        icon.contentTintColor = .secondaryLabelColor
        icon.hideFromAccessibility()
        let fieldRow = FormGridView.row([icon, field], spacing: 6)
        fieldRow.alignment = .centerY
        let heading = FormGridView.heading(loc("goToFolder.title"))
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: width + 22).isActive = true
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(goButton, in: .trailing)
        let stack = NSStackView(views: [heading, fieldRow, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing + 2
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        window = DialogWindow(contentView: stack, title: loc("goToFolder.title"))
        window.cancelButton = cancelButton
        super.init()
        field.delegate = self
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked(_:))
        goButton.target = self
        goButton.action = #selector(goPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = field
        updateGoButton()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        updateTask?.cancel()
    }

    /// Shows the sheet; returns the text to go to, `nil` = cancelled.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> String? {
        let session = DialogSession<String?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.field)
            self.field.currentEditor()?.selectAll(nil)
        }
        await refreshSuggestions()
        return await session.run(cancelResult: nil)
    }

    /// Recomputes the suggestions for the field's text.
    public func refreshSuggestions() async {
        let rows = await completion.suggestions(for: field.stringValue)
        suggestions = rows
        tableView.reloadData()
        tableView.deselectAll(nil)
        let count = rows.count
        if count > 0 {
            feedback.announce(loc("accessibility.goToFolder.suggestions \(count)"), priority: .low)
        }
    }

    private func updateGoButton() {
        goButton.isEnabled = !field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Types text into the field (tests and the list).
    public func setText(_ text: String) async {
        field.stringValue = text
        updateGoButton()
        await refreshSuggestions()
    }

    // MARK: Keys

    public func controlTextDidChange(_ obj: Notification) {
        guard !isApplyingSuggestion else { return }
        updateGoButton()
        updateTask?.cancel()
        updateTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            await self?.refreshSuggestions()
        }
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(by: 1)
            return true
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(by: -1)
            return true
        case #selector(NSResponder.insertTab(_:)):
            return completeSelection()
        default:
            return false
        }
    }

    /// ↓/↑: selects the next/previous suggestion and puts its text into the field.
    public func moveSelection(by delta: Int) {
        guard !suggestions.isEmpty else { return }
        let current = tableView.selectedRow
        let next = current < 0 ? (delta > 0 ? 0 : suggestions.count - 1) : min(max(current + delta, 0), suggestions.count - 1)
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
        apply(suggestions[next])
    }

    /// ⇥: completes the selected (or first) suggestion; returns whether something was completed.
    @discardableResult
    public func completeSelection() -> Bool {
        let index = tableView.selectedRow >= 0 ? tableView.selectedRow : 0
        guard suggestions.indices.contains(index) else { return false }
        apply(suggestions[index])
        Task { await refreshSuggestions() }
        return true
    }

    private func apply(_ suggestion: GoToFolderSuggestion) {
        isApplyingSuggestion = true
        field.stringValue = suggestion.insertionText
        if let editor = field.currentEditor() {
            editor.string = suggestion.insertionText
            editor.selectedRange = NSRange(location: (suggestion.insertionText as NSString).length, length: 0)
        }
        isApplyingSuggestion = false
        updateGoButton()
    }

    @objc private func rowClicked(_ sender: Any?) {
        guard suggestions.indices.contains(tableView.clickedRow) else { return }
        apply(suggestions[tableView.clickedRow])
        Task { await refreshSuggestions() }
    }

    @objc private func goPressed(_ sender: Any?) {
        let text = field.currentEditor()?.string ?? field.stringValue
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            feedback.refuse(loc("goToFolder.problem.empty"))
            return
        }
        session?.finish(trimmed)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { suggestions.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let suggestion = suggestions[row]
        let cell = NSTableCellView()
        let symbol: String = switch suggestion.kind {
        case .folder: "folder"
        case .file: "doc"
        case .history: "clock"
        }
        let image = NSImageView(image: SymbolCatalog.image(symbol, accessibilityDescription: nil))
        image.contentTintColor = .secondaryLabelColor
        image.hideFromAccessibility()
        let title = NSTextField(labelWithString: suggestion.title)
        title.lineBreakMode = .byTruncatingMiddle
        let detail = NSTextField(labelWithString: suggestion.detail)
        detail.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingMiddle
        detail.isHidden = suggestion.detail.isEmpty
        let text = FormGridView.column([title, detail], spacing: 1)
        let row = FormGridView.row([image, text], spacing: 8)
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            row.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
            row.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        let badge: String = switch suggestion.kind {
        case .folder: loc("goToFolder.badge.folder")
        case .file: loc("goToFolder.badge.file")
        case .history: loc("goToFolder.badge.history")
        }
        cell.setAccessibleName([suggestion.title, badge].joined(separator: ", "))
        cell.setAccessibilityHelp(suggestion.detail.isEmpty ? nil : suggestion.detail)
        return cell
    }
}

/// Runs Go to Folder for `DialogPresenting.goToFolder(_:anchor:)`.
public final class GoToFolderDialog {
    /// The app model.
    public let app: AppModel
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows, `nil` = app-modal.
    public var placement: DialogPlacementResolver?
    /// The sheet shown last (tests).
    public private(set) var currentSheet: GoToFolderSheet?

    /// A runner.
    public init(app: AppModel, environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver? = nil) {
        self.app = app
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    /// `DialogPresenting.goToFolder(_:anchor:)`: the typed text, `nil` = cancelled.
    public func goToFolder(_ request: GoToFolderRequest, anchor: DialogAnchor) async -> String? {
        let placement = placement?.placement(for: DialogAnchor(windowID: anchor.windowID)) ?? .applicationModal
        return await goToFolder(request, placement: placement)
    }

    /// Go to Folder at an explicit placement.
    public func goToFolder(_ request: GoToFolderRequest, placement: DialogPlacement) async -> String? {
        let sheet = GoToFolderSheet(request: request, app: app)
        sheet.feedback = DialogFeedback(environment: environment)
        currentSheet = sheet
        environment.announce(sheet.window.title, .medium)
        return await sheet.run(host: host, placement: placement)
    }
}
