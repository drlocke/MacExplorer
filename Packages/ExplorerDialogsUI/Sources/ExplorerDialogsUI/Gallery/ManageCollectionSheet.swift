import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The state of the Manage Collection sheet (PANE-059): the folders of the Gallery's
/// collection, added and removed until OK.
///
/// A folder that is already included, or that lies inside an included folder, is accepted
/// without a second row (the Gallery shows its pictures once). The last folder cannot be
/// removed.
@MainActor
public final class ManageCollectionModel {
    /// One folder of the list.
    public struct Folder: Hashable, Sendable {
        /// The folder.
        public var url: URL
        /// Its display name.
        public var name: String
        /// Its path for display ("~/Pictures").
        public var path: String
    }

    /// The folders in list order.
    public private(set) var folders: [Folder]
    private let displayName: (URL) -> String
    private let homeDirectory: URL

    /// A model over the current collection.
    public init(folders: [URL], homeDirectory: URL, displayName: @escaping (URL) -> String) {
        self.displayName = displayName
        self.homeDirectory = homeDirectory
        self.folders = []
        add(folders)
    }

    /// Whether [−] can remove a folder (never the last one).
    public var canRemove: Bool { folders.count > 1 }

    /// Adds folders chosen with [+]; returns the indices of the rows that were added.
    @discardableResult
    public func add(_ urls: [URL]) -> [Int] {
        var added: [Int] = []
        for url in urls {
            let path = url.standardizedFileURL.dialogPath
            let covered = folders.contains { folder in
                let existing = folder.url.standardizedFileURL.dialogPath
                return path == existing || path.hasPrefix(existing == "/" ? "/" : existing + "/")
            }
            guard !covered else { continue }
            folders.append(Folder(url: URL(filePath: path, directoryHint: .isDirectory), name: displayName(url), path: displayPath(of: path)))
            added.append(folders.count - 1)
        }
        return added
    }

    /// Removes the folder at `index` unless it is the last one; returns whether it did.
    @discardableResult
    public func remove(at index: Int) -> Bool {
        guard canRemove, folders.indices.contains(index) else { return false }
        folders.remove(at: index)
        return true
    }

    /// The folders OK stores.
    public var urls: [URL] { folders.map(\.url) }

    private func displayPath(of path: String) -> String {
        let home = homeDirectory.standardizedFileURL.dialogPath
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}

/// The Manage Collection sheet of the Gallery (PANE-059): "Folders you include appear in the
/// Gallery. Their files stay where they are.", the folders (icon, name, path), [+] (a folder
/// chooser with multiple selection) and [−] (disabled for the last folder), [Cancel] [OK].
///
/// Nothing is stored before OK; Cancel leaves `navigation.gallery.collection` unchanged.
public final class ManageCollectionSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// Announcements (set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: ManageCollectionModel
    /// The window.
    public let window: DialogWindow
    /// The folder list.
    public let tableView = NSTableView()
    /// [+].
    public let addButton: NSButton
    /// [−].
    public let removeButton: NSButton
    /// [OK].
    public let okButton: DialogButton
    /// [Cancel].
    public let cancelButton: DialogButton
    private let chooser: any FolderChoosing
    private var session: DialogSession<[URL]?>?

    /// A sheet for `model`; [+] asks `chooser`.
    public init(model: ManageCollectionModel, chooser: any FolderChoosing) {
        self.model = model
        self.chooser = chooser
        let width: CGFloat = 460
        addButton = Self.listButton(symbol: "plus", label: loc("manageCollection.add"), identifier: "manageCollection.add")
        removeButton = Self.listButton(symbol: "minus", label: loc("manageCollection.remove"), identifier: "manageCollection.remove")
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        for (identifier, title, columnWidth) in [("name", loc("manageCollection.column.name"), CGFloat(170)),
                                                 ("path", loc("manageCollection.column.path"), width - 200)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = columnWidth
            tableView.addTableColumn(column)
        }
        tableView.rowHeight = 22
        tableView.style = .inset
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.allowsMultipleSelection = false
        tableView.setAccessibleName(loc("manageCollection.listLabel"))
        tableView.setAccessibilityIdentifier("manageCollection.list")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 180).isActive = true
        let heading = FormGridView.heading(loc("manageCollection.title"))
        let explanation = FormGridView.note(loc("manageCollection.explanation"), width: width)
        explanation.setAccessibilityIdentifier("manageCollection.explanation")
        let listButtons = FormGridView.row([addButton, removeButton], spacing: 0)
        let buttons = SheetBuilder.buttonRow([cancelButton, okButton], width: width)
        let content = SheetBuilder.content([heading, explanation, scroll, listButtons, buttons])
        window = SheetBuilder.window(content: content, title: loc("manageCollection.title"), cancelButton: cancelButton, initialFirstResponder: tableView)
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        addButton.target = self
        addButton.action = #selector(addPressed(_:))
        removeButton.target = self
        removeButton.action = #selector(removePressed(_:))
        okButton.target = self
        okButton.action = #selector(okPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        tableView.reloadData()
        if !model.folders.isEmpty { tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
        updateButtons()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    private static func listButton(symbol: String, label: String, identifier: String) -> NSButton {
        let button = NSButton(image: SymbolCatalog.image(symbol, accessibilityDescription: label), target: nil, action: nil)
        button.bezelStyle = .smallSquare
        sizeToHitTarget(button)
        button.setAccessibleName(label)
        button.setAccessibilityIdentifier(identifier)
        button.toolTip = label
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 24).isActive = true
        return button
    }

    /// Shows the sheet; the folders on OK, `nil` on Cancel.
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> [URL]? {
        let session = DialogSession<[URL]?>(window: window, host: host, placement: placement)
        self.session = session
        session.onPresented = { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.tableView)
        }
        return await session.run(cancelResult: nil)
    }

    private func updateButtons() {
        let hasSelection = model.folders.indices.contains(tableView.selectedRow)
        removeButton.isEnabled = hasSelection && model.canRemove
        removeButton.toolTip = model.canRemove ? loc("manageCollection.remove") : loc("manageCollection.removeLast")
        removeButton.setAccessibilityHelp(model.canRemove ? nil : loc("manageCollection.removeLast"))
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { model.folders.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard model.folders.indices.contains(row) else { return nil }
        let folder = model.folders[row]
        let cell = NSTableCellView()
        let text = NSTextField(labelWithString: tableColumn?.identifier.rawValue == "path" ? folder.path : folder.name)
        text.lineBreakMode = tableColumn?.identifier.rawValue == "path" ? .byTruncatingMiddle : .byTruncatingTail
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        var leading = text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2)
        if tableColumn?.identifier.rawValue == "name" {
            let image = NSImageView(image: SymbolCatalog.image("folder", accessibilityDescription: nil))
            image.contentTintColor = .controlAccentColor
            image.hideFromAccessibility()
            image.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(image)
            cell.imageView = image
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 16),
            ])
            leading = text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6)
        }
        NSLayoutConstraint.activate([
            leading,
            text.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -2),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        cell.setAccessibleName(loc("manageCollection.rowLabel \(folder.name) \(folder.path)"))
        return cell
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    // MARK: Actions

    @objc private func addPressed(_ sender: Any?) {
        Task { await addFolders() }
    }

    /// [+]: the folder chooser with multiple selection; the new folders are selected.
    public func addFolders() async {
        let start = model.folders.first?.url.deletingLastPathComponent()
        guard let chosen = await chooser.chooseFolders(title: loc("manageCollection.chooseMessage"), prompt: loc("manageCollection.choosePrompt"),
                                                       startingAt: start, parent: window), !chosen.isEmpty else { return }
        let added = model.add(chosen)
        tableView.reloadData()
        if let last = added.last {
            tableView.selectRowIndexes(IndexSet(integer: last), byExtendingSelection: false)
            tableView.scrollRowToVisible(last)
            feedback.announce(loc("manageCollection.added \(model.folders[last].name)"))
        }
        updateButtons()
    }

    @objc private func removePressed(_ sender: Any?) {
        removeSelected()
    }

    /// [−]: removes the selected folder (never the last one).
    public func removeSelected() {
        let row = tableView.selectedRow
        guard model.folders.indices.contains(row) else { return }
        let name = model.folders[row].name
        guard model.remove(at: row) else {
            feedback.refuse(loc("manageCollection.removeLast"))
            return
        }
        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(integer: min(row, model.folders.count - 1)), byExtendingSelection: false)
        feedback.announce(loc("manageCollection.removed \(name)"))
        updateButtons()
    }

    @objc private func okPressed(_ sender: Any?) {
        session?.finish(model.urls)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

/// Runs Manage Collection… (PANE-059) for the Gallery's command and the Settings button.
public final class GalleryDialogs {
    /// The app model.
    public let app: AppModel
    /// The environment.
    public let environment: DialogEnvironment
    /// The host.
    public let host: any DialogPresentationHost
    /// Resolves anchors to browser windows.
    public let placement: DialogPlacementResolver
    /// [+] of the sheet.
    public var chooser: any FolderChoosing
    /// The sheet shown last (tests).
    public private(set) var currentSheet: ManageCollectionSheet?

    /// A runner.
    public init(app: AppModel, environment: DialogEnvironment, host: any DialogPresentationHost, placement: DialogPlacementResolver,
                chooser: any FolderChoosing) {
        self.app = app
        self.environment = environment
        self.host = host
        self.placement = placement
        self.chooser = chooser
    }

    /// Manage Collection… on the anchor's window.
    public func manageCollection(anchor: DialogAnchor) async {
        await manageCollection(placement: placement.placement(for: DialogAnchor(windowID: anchor.windowID)))
    }

    /// Manage Collection… at an explicit placement; OK stores the folders and the Gallery's
    /// query restarts. Returns the stored folders, `nil` when cancelled.
    @discardableResult
    public func manageCollection(placement: DialogPlacement) async -> [URL]? {
        let app = app
        let model = ManageCollectionModel(folders: app.gallery.collection.map(\.url), homeDirectory: app.homeDirectory) { [weak app] url in
            app?.displayName(ofFolder: url) ?? FileNameCodec.displayName(of: url)
        }
        let sheet = ManageCollectionSheet(model: model, chooser: chooser)
        sheet.feedback = DialogFeedback(environment: environment)
        currentSheet = sheet
        environment.announce(sheet.window.title, .medium)
        guard let folders = await sheet.run(host: host, placement: placement) else { return nil }
        await app.gallery.setCollection(folders)
        return folders
    }
}
