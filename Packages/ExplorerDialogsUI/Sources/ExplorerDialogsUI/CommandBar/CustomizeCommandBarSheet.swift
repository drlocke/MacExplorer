import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerStores
import Foundation

/// The state of Customize Command Bar (CMD-048, D-17): the commands the bar can hold (every
/// provided action, toggle and submenu command, grouped by category, with search) and the bar's
/// base items. Every change is stored at once in `CommandBarLayoutStore`, so every window's bar
/// follows immediately; "…" (See more) cannot be removed; contextual groups are not offered.
@MainActor
public final class CustomizeCommandBarModel {
    /// One group of the available list.
    public struct Group: Hashable, Sendable {
        /// The category title.
        public var title: String
        /// The commands in catalog order.
        public var commands: [CommandID]
    }

    /// One row of the available list: a category heading or a command.
    public enum Row: Hashable, Sendable {
        case heading(String)
        case command(CommandID)
    }

    /// The layout store.
    public let store: CommandBarLayoutStore
    /// The settings (`view.commandBarLabels`); `nil` hides the label mode.
    public let settings: SettingsStore?
    /// The search text of the available list.
    public var searchText = ""

    /// A model over the stores.
    public init(store: CommandBarLayoutStore, settings: SettingsStore? = nil) {
        self.store = store
        self.settings = settings
    }

    /// The label mode of the bar (`view.commandBarLabels`: Automatic, Always Show Labels, Icons Only).
    public var labelMode: CommandBarLayout.LabelMode {
        get { settings?.settings[AppSettings.Keys.viewCommandBarLabels] ?? .automatic }
        set { _ = settings?.set(newValue, for: AppSettings.Keys.viewCommandBarLabels) }
    }

    /// The bar's base items in order.
    public var items: [CommandID] { store.items }

    /// Whether the layout differs from the default.
    public var isCustomized: Bool { store.isCustomized }

    /// The available commands that are not on the bar, grouped by category and filtered by the
    /// search text (title, category or identifier).
    public var available: [Group] {
        let onBar = Set(items)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var groups: [Group] = []
        var index: [String: Int] = [:]
        for descriptor in CommandBarLayout.customizableCommands where !onBar.contains(descriptor.id) {
            let category = descriptor.category?.title ?? ""
            if !query.isEmpty {
                let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
                let title = CommandBarLayout.label(for: descriptor.id)
                guard title.range(of: query, options: options) != nil || category.range(of: query, options: options) != nil
                        || descriptor.id.rawValue.range(of: query, options: options) != nil else { continue }
            }
            if let position = index[category] {
                groups[position].commands.append(descriptor.id)
            } else {
                index[category] = groups.count
                groups.append(Group(title: category, commands: [descriptor.id]))
            }
        }
        return groups
    }

    /// The available list flattened into headings and commands.
    public var availableRows: [Row] {
        available.flatMap { group in [Row.heading(group.title)] + group.commands.map(Row.command) }
    }

    /// Whether a bar item can be removed ("…" cannot).
    public func canRemove(_ command: CommandID) -> Bool { !CommandBarLayout.requiredItems.contains(command) }

    /// Adds a command at `index` (before "…" when `nil`).
    public func add(_ command: CommandID, at index: Int? = nil) {
        store.add(command, at: index)
    }

    /// Removes a command from the bar.
    public func remove(_ command: CommandID) {
        guard canRemove(command) else { return }
        store.remove(command)
    }

    /// Moves the item at `source` to `destination`.
    public func move(from source: Int, to destination: Int) {
        store.move(from: source, to: destination)
    }

    /// Whether the layout or the label mode differs from the default.
    public var canRestoreDefaults: Bool { isCustomized || labelMode != .automatic }

    /// Restores the default layout and label mode (after the confirmation); returns the previous
    /// layout.
    @discardableResult
    public func restoreDefaults() -> [CommandID]? {
        if settings != nil { labelMode = .automatic }
        return store.restoreDefaults()
    }

    /// The title of a command in the lists ("Undo", "Properties").
    public static func title(of command: CommandID) -> String { CommandBarLayout.label(for: command) }
}

/// The Customize Command Bar sheet: the available commands (search field, grouped by category)
/// on the leading side, the bar's items on the trailing side with [Add] [Remove] [Move Up]
/// [Move Down] and drag reordering, [Restore Defaults…] and [Done].
public final class CustomizeCommandBarSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    /// Refusals and announcements (A11Y-G020, A11Y-G121; set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: CustomizeCommandBarModel
    /// The window.
    public let window: DialogWindow
    /// The search field of the available list.
    public let searchField = NSSearchField()
    /// The available commands.
    public let availableTable = NSTableView()
    /// The bar's items.
    public let itemsTable = NSTableView()
    /// [Add].
    public let addButton: NSButton
    /// [Remove].
    public let removeButton: NSButton
    /// [Move Up].
    public let upButton: NSButton
    /// [Move Down].
    public let downButton: NSButton
    /// "Button labels:" (`view.commandBarLabels`).
    public let labelModePopUp: NSPopUpButton
    /// [Restore Defaults…].
    public let restoreButton: DialogButton
    /// [Done].
    public let doneButton: DialogButton
    /// Asks before Restore Defaults (D-10); installed by the runner.
    public var confirmRestore: () async -> Bool = { true }
    private var rows: [CustomizeCommandBarModel.Row] = []
    private var session: DialogSession<Void>?
    private static let dragType = NSPasteboard.PasteboardType("de.macexplorer.commandBarItem")

    /// A sheet for `model`.
    public init(model: CustomizeCommandBarModel) {
        self.model = model
        let listWidth: CGFloat = 260
        addButton = makeButton(loc("commandBar.customize.add"), identifier: "commandBar.add", target: nil, action: nil)
        removeButton = makeButton(loc("commandBar.customize.remove"), identifier: "commandBar.remove", target: nil, action: nil)
        upButton = makeButton(loc("commandBar.customize.moveUp"), identifier: "commandBar.moveUp", target: nil, action: nil)
        downButton = makeButton(loc("commandBar.customize.moveDown"), identifier: "commandBar.moveDown", target: nil, action: nil)
        restoreButton = DialogButton(spec: DialogButtonSpec(id: "restore", title: loc("commandBar.customize.restore"), role: .auxiliary), target: nil, action: nil)
        labelModePopUp = SheetBuilder.popUp(identifier: "commandBar.labelMode", label: loc("commandBar.customize.labels").trimmingColon)
        for mode in CommandBarLayout.LabelMode.allCases { SheetBuilder.addItem(mode.title, identifier: mode.rawValue, to: labelModePopUp) }
        doneButton = DialogButton(spec: DialogButtonSpec(id: "done", title: loc("commandBar.customize.done"), role: .default), target: nil, action: nil)
        searchField.placeholderString = loc("commandBar.customize.search")
        searchField.setAccessibleName(loc("commandBar.customize.search"))
        searchField.setAccessibilityIdentifier("commandBar.search")
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.widthAnchor.constraint(equalToConstant: listWidth).isActive = true
        func makeList(_ table: NSTableView, label: String, identifier: String) -> NSScrollView {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("command"))
            column.width = listWidth - 20
            table.addTableColumn(column)
            table.headerView = nil
            table.rowHeight = 24
            table.style = .inset
            table.setAccessibleName(label)
            table.setAccessibilityIdentifier(identifier)
            let scroll = NSScrollView()
            scroll.documentView = table
            scroll.hasVerticalScroller = true
            scroll.borderType = .bezelBorder
            scroll.translatesAutoresizingMaskIntoConstraints = false
            scroll.widthAnchor.constraint(equalToConstant: listWidth).isActive = true
            scroll.heightAnchor.constraint(equalToConstant: 320).isActive = true
            return scroll
        }
        let availableScroll = makeList(availableTable, label: loc("commandBar.customize.available"), identifier: "commandBar.available")
        let itemsScroll = makeList(itemsTable, label: loc("commandBar.customize.items"), identifier: "commandBar.items")
        let availableHeading = NSTextField(labelWithString: loc("commandBar.customize.available"))
        availableHeading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let itemsHeading = NSTextField(labelWithString: loc("commandBar.customize.items"))
        itemsHeading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let leftColumn = FormGridView.column([availableHeading, searchField, availableScroll])
        for button in [addButton, removeButton, upButton, downButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 120).isActive = true
        }
        let middle = FormGridView.column([addButton, removeButton, upButton, downButton], spacing: DialogMetrics.spacing)
        middle.alignment = .centerX
        middle.edgeInsets = NSEdgeInsets(top: 140, left: 0, bottom: 0, right: 0)
        // The bar list lines up with the available list below its search field.
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.heightAnchor.constraint(equalToConstant: searchField.fittingSize.height).isActive = true
        let rightColumn = FormGridView.column([itemsHeading, spacer, itemsScroll])
        let lists = NSStackView(views: [leftColumn, middle, rightColumn])
        lists.orientation = .horizontal
        lists.alignment = .top
        lists.spacing = DialogMetrics.groupSpacing
        let heading = FormGridView.heading(loc("commandBar.customize.title"))
        let intro = FormGridView.note(loc("commandBar.customize.intro"), width: 640)
        let buttons = SheetBuilder.buttonRow([restoreButton, doneButton], width: 660)
        let labelRow = FormGridView.row([NSTextField(labelWithString: loc("commandBar.customize.labels")), labelModePopUp])
        labelRow.alignment = .centerY
        labelRow.isHidden = model.settings == nil
        let content = SheetBuilder.content([heading, intro, lists, labelRow, buttons])
        window = SheetBuilder.window(content: content, title: loc("commandBar.customize.title"), cancelButton: doneButton, initialFirstResponder: searchField)
        super.init()
        for table in [availableTable, itemsTable] {
            table.dataSource = self
            table.delegate = self
            table.target = self
        }
        availableTable.doubleAction = #selector(addPressed(_:))
        itemsTable.doubleAction = #selector(removePressed(_:))
        itemsTable.registerForDraggedTypes([Self.dragType])
        availableTable.registerForDraggedTypes([Self.dragType])
        itemsTable.setDraggingSourceOperationMask(.move, forLocal: true)
        availableTable.setDraggingSourceOperationMask(.copy, forLocal: true)
        searchField.delegate = self
        addButton.target = self
        addButton.action = #selector(addPressed(_:))
        removeButton.target = self
        removeButton.action = #selector(removePressed(_:))
        upButton.target = self
        upButton.action = #selector(upPressed(_:))
        downButton.target = self
        downButton.action = #selector(downPressed(_:))
        restoreButton.target = self
        restoreButton.action = #selector(restorePressed(_:))
        labelModePopUp.target = self
        labelModePopUp.action = #selector(labelModeChosen(_:))
        doneButton.target = self
        doneButton.action = #selector(donePressed(_:))
        reload()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the sheet until Done.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async {
        let session = DialogSession<Void>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.searchField)
        }
        await session.run(cancelResult: ())
    }

    /// Reloads both lists (after every change).
    public func reload() {
        let selectedItem = itemsTable.selectedRow >= 0 && itemsTable.selectedRow < model.items.count ? model.items[itemsTable.selectedRow] : nil
        rows = model.availableRows
        availableTable.reloadData()
        itemsTable.reloadData()
        if let selectedItem, let index = model.items.firstIndex(of: selectedItem) {
            itemsTable.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
        updateButtons()
    }

    private func updateButtons() {
        let available = availableTable.selectedRow
        addButton.isEnabled = rows.indices.contains(available) && { if case .command = rows[available] { return true }; return false }()
        let item = itemsTable.selectedRow
        let items = model.items
        removeButton.isEnabled = items.indices.contains(item) && model.canRemove(items[item])
        upButton.isEnabled = items.indices.contains(item) && item > 0
        downButton.isEnabled = items.indices.contains(item) && item < items.count - 1
        restoreButton.isEnabled = model.canRestoreDefaults
        SheetBuilder.select(model.labelMode.rawValue, in: labelModePopUp)
    }

    @objc private func labelModeChosen(_ sender: NSPopUpButton) {
        guard let raw = SheetBuilder.selectedIdentifier(of: sender), let mode = CommandBarLayout.LabelMode(rawValue: raw) else { return }
        model.labelMode = mode
        updateButtons()
    }

    // MARK: Actions

    /// Adds the selected available command before "…" (or after the selected bar item).
    @objc public func addPressed(_ sender: Any?) {
        let row = availableTable.selectedRow
        guard rows.indices.contains(row), case .command(let command) = rows[row] else { return }
        let position = itemsTable.selectedRow >= 0 ? itemsTable.selectedRow + 1 : nil
        model.add(command, at: position)
        reload()
        if let index = model.items.firstIndex(of: command) {
            itemsTable.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            updateButtons()
        }
        announce(loc("accessibility.commandBar.added \(CustomizeCommandBarModel.title(of: command))"))
    }

    /// Removes the selected bar item.
    @objc public func removePressed(_ sender: Any?) {
        let row = itemsTable.selectedRow
        let items = model.items
        guard items.indices.contains(row), model.canRemove(items[row]) else {
            feedback.refuse(loc("commandBar.problem.cantRemove"))
            return
        }
        model.remove(items[row])
        reload()
        announce(loc("accessibility.commandBar.removed \(CustomizeCommandBarModel.title(of: items[row]))"))
    }

    /// Moves the selected bar item up.
    @objc public func upPressed(_ sender: Any?) { moveSelection(by: -1) }

    /// Moves the selected bar item down.
    @objc public func downPressed(_ sender: Any?) { moveSelection(by: 1) }

    private func moveSelection(by offset: Int) {
        let row = itemsTable.selectedRow
        let target = row + offset
        guard model.items.indices.contains(row), model.items.indices.contains(target) else { return }
        let command = model.items[row]
        model.move(from: row, to: target)
        reload()
        itemsTable.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
        updateButtons()
        announce(loc("accessibility.commandBar.moved \(CustomizeCommandBarModel.title(of: command)) \(String(target + 1))"))
    }

    @objc private func restorePressed(_ sender: Any?) {
        Task {
            guard await confirmRestore() else { return }
            model.restoreDefaults()
            reload()
        }
    }

    @objc private func donePressed(_ sender: Any?) {
        session?.finish(())
    }

    private func announce(_ text: String) {
        feedback.announce(text)
    }

    // MARK: Search

    public func controlTextDidChange(_ notification: Notification) {
        model.searchText = searchField.stringValue
        reload()
    }

    // MARK: Tables

    public func numberOfRows(in tableView: NSTableView) -> Int {
        tableView === availableTable ? rows.count : model.items.count
    }

    public func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        guard tableView === availableTable, rows.indices.contains(row), case .heading = rows[row] else { return false }
        return true
    }

    public func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        !self.tableView(tableView, isGroupRow: row)
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let title: String
        var symbol: NSImage?
        var isHeading = false
        if tableView === availableTable {
            switch rows[row] {
            case .heading(let text):
                title = text
                isHeading = true
            case .command(let command):
                title = CustomizeCommandBarModel.title(of: command)
                symbol = SymbolCatalog.image(for: command)
            }
        } else {
            let command = model.items[row]
            title = CustomizeCommandBarModel.title(of: command)
            symbol = SymbolCatalog.image(for: command)
        }
        let label = NSTextField(labelWithString: title)
        label.lineBreakMode = .byTruncatingTail
        if isHeading {
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
            label.textColor = .secondaryLabelColor
        }
        var views: [NSView] = []
        if let symbol {
            let image = NSImageView(image: symbol)
            image.contentTintColor = .secondaryLabelColor
            image.hideFromAccessibility()
            image.translatesAutoresizingMaskIntoConstraints = false
            image.widthAnchor.constraint(equalToConstant: 18).isActive = true
            views.append(image)
        }
        views.append(label)
        let stack = FormGridView.row(views, spacing: 6)
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        cell.setAccessibleName(title)
        return cell
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    public func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        let item = NSPasteboardItem()
        if tableView === itemsTable {
            item.setString("item:\(row)", forType: Self.dragType)
        } else {
            guard rows.indices.contains(row), case .command(let command) = rows[row] else { return nil }
            item.setString("command:" + command.rawValue, forType: Self.dragType)
        }
        return item
    }

    public func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int,
                          proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard let payload = info.draggingPasteboard.string(forType: Self.dragType) else { return [] }
        if tableView === itemsTable {
            tableView.setDropRow(row, dropOperation: .above)
            return payload.hasPrefix("item:") ? .move : .copy
        }
        // Dropping a bar item on the available list removes it.
        return payload.hasPrefix("item:") ? .delete : []
    }

    public func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int,
                          dropOperation: NSTableView.DropOperation) -> Bool {
        guard let payload = info.draggingPasteboard.string(forType: Self.dragType) else { return false }
        return performDrop(payload, on: tableView === itemsTable ? .items : .available, row: row)
    }

    /// Where a drag ends.
    public enum DropTarget: Hashable, Sendable {
        case items
        case available
    }

    /// Applies a drop (`item:<row>` or `command:<id>`) at `row` of a list (the drag and drop
    /// path, also for tests).
    @discardableResult
    public func performDrop(_ payload: String, on target: DropTarget, row: Int) -> Bool {
        if payload.hasPrefix("item:"), let source = Int(payload.dropFirst("item:".count)), model.items.indices.contains(source) {
            switch target {
            case .items:
                let destination = source < row ? row - 1 : row
                model.move(from: source, to: destination)
            case .available:
                let command = model.items[source]
                guard model.canRemove(command) else { return false }
                model.remove(command)
            }
            reload()
            return true
        }
        if payload.hasPrefix("command:"), target == .items {
            model.add(CommandID(rawValue: String(payload.dropFirst("command:".count))), at: row)
            reload()
            return true
        }
        return false
    }
}

/// Runs Customize Command Bar for `DialogPresenting.customizeCommandBar(anchor:)`.
public final class CommandBarDialogs {
    /// The app model.
    public let app: AppModel
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows.
    public var placement: DialogPlacementResolver?
    /// The sheet shown now (one at a time).
    public private(set) var currentSheet: CustomizeCommandBarSheet?

    /// A runner.
    public init(app: AppModel, environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver? = nil) {
        self.app = app
        self.environment = environment
        self.host = host
        self.placement = placement
    }

    /// Opens the sheet on the anchor's window (brings an open one forward instead).
    public func customizeCommandBar(anchor: DialogAnchor) {
        if let currentSheet {
            currentSheet.window.makeKeyAndOrderFront(nil)
            return
        }
        let placement = placement?.placement(for: DialogAnchor(windowID: anchor.windowID)) ?? .applicationModal
        let sheet = CustomizeCommandBarSheet(model: CustomizeCommandBarModel(store: app.stores.commandBar, settings: app.stores.settings))
        sheet.feedback = DialogFeedback(environment: environment)
        let environment = environment
        let host = host
        sheet.confirmRestore = { [weak sheet] in
            let content = AlertContent(message: loc("commandBar.customize.restoreQuestion"), informativeText: loc("commandBar.customize.restoreDetail"),
                                       style: .warning,
                                       buttons: [DialogButtonSpec(id: "restore", title: loc("commandBar.customize.restoreButton"), role: .default),
                                                 DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel)])
            let parent: DialogPlacement = sheet.map { .sheet(parent: $0.window) } ?? .applicationModal
            return await AlertRunner.run(content, environment: environment, host: host, placement: parent).buttonID == "restore"
        }
        currentSheet = sheet
        environment.announce(sheet.window.title, .medium)
        Task { [weak self] in
            await sheet.run(host: host, placement: placement)
            self?.currentSheet = nil
        }
    }
}
