import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerStores
import Foundation

// MARK: - Model

/// The edits of a Library Properties window (PANE-164, DEV-108), applied to ExplorerStores'
/// ``LibraryStore`` with Apply or OK.
public struct LibraryPropertiesDraft: Hashable, Sendable {
    /// One library location.
    public struct Location: Hashable, Sendable, Identifiable {
        /// The folder (its last known place when unavailable).
        public var url: URL
        /// Whether the folder can be used.
        public var status: BookmarkResolution.Status
        /// The index in the stored library, `nil` for a folder added in this window.
        public var storedIndex: Int?

        /// A location.
        public init(url: URL, status: BookmarkResolution.Status, storedIndex: Int?) {
            self.url = url
            self.status = status
            self.storedIndex = storedIndex
        }

        public var id: String { url.dialogPath }
    }

    /// The locations in order.
    public var locations: [Location]
    /// The path of the default save location, `nil` for none.
    public var saveLocationPath: String?
    /// "Optimize this library for".
    public var optimizeFor: Library.OptimizeFor
    /// "Shown in navigation pane".
    public var showInNavigationPane: Bool
    /// The icon (an SF Symbol or `path:<file>`), `nil` for the default.
    public var icon: String?

    /// A draft.
    public init(locations: [Location], saveLocationPath: String?, optimizeFor: Library.OptimizeFor, showInNavigationPane: Bool, icon: String?) {
        self.locations = locations
        self.saveLocationPath = saveLocationPath
        self.optimizeFor = optimizeFor
        self.showInNavigationPane = showInNavigationPane
        self.icon = icon
    }

    /// The draft of a stored library.
    public init(_ resolved: LibraryStore.ResolvedLibrary) {
        let library = resolved.library
        locations = resolved.locations.enumerated().map { Location(url: $1.url, status: $1.status, storedIndex: $0) }
        saveLocationPath = library.defaultSaveLocationIndex.flatMap { resolved.locations.indices.contains($0) ? resolved.locations[$0].url.dialogPath : nil }
        optimizeFor = library.optimizeFor
        showInNavigationPane = library.showInNavigationPane
        icon = library.icon
    }

    /// The index of the save location in ``locations``.
    public var saveLocationIndex: Int? { locations.firstIndex { $0.id == saveLocationPath } }
}

/// The state of a Library Properties window: the stored library, the draft, the live size of
/// the locations and Apply.
@MainActor
public final class LibraryPropertiesModel {
    /// The library.
    public let libraryID: LibraryID
    /// The app model (the library store, the folder picker).
    public let app: AppModel
    /// Live folder sizes.
    public let dataSource: any PropertiesDataSource
    /// The stored library as loaded, `nil` before loading or when it was deleted.
    public private(set) var stored: LibraryStore.ResolvedLibrary?
    /// The draft (what the window shows).
    public private(set) var draft: LibraryPropertiesDraft?
    /// The summed logical size of the available locations.
    public private(set) var totalSize: Int64 = 0
    /// Whether the size walk is running.
    public private(set) var isCalculatingSize = false
    /// Called after every change of the draft, the size or the stored library.
    public var onChange: (() -> Void)?

    private var sizeTask: Task<Void, Never>?
    private var sizeParts: [String: Int64] = [:]
    private var isStopped = false

    /// A model.
    public init(libraryID: LibraryID, app: AppModel, dataSource: any PropertiesDataSource) {
        self.libraryID = libraryID
        self.app = app
        self.dataSource = dataSource
    }

    isolated deinit {
        sizeTask?.cancel()
    }

    private var store: LibraryStore { app.stores.libraries }

    /// The library's name ("Documents" / „Dokumente“).
    public var name: String { stored?.library.displayName ?? store.library(libraryID)?.displayName ?? "" }

    /// Whether the draft differs from the stored library.
    public var hasChanges: Bool {
        guard let stored, let draft else { return false }
        return draft != LibraryPropertiesDraft(stored)
    }

    /// Loads the stored library (locations resolved without mounting) and restarts the size walk.
    public func load() async {
        stored = await store.resolvedLibrary(libraryID)
        draft = stored.map(LibraryPropertiesDraft.init)
        guard !isStopped else { return }
        onChange?()
        startSizes()
    }

    /// Stops the size walk (the window closed).
    public func stop() {
        isStopped = true
        sizeTask?.cancel()
        sizeTask = nil
        isCalculatingSize = false
    }

    // MARK: Size ("Size of files in library", PANE-135 engine)

    /// Sums the live sizes of the available locations (dataless files are not downloaded).
    public func startSizes() {
        sizeTask?.cancel()
        let folders = draft?.locations.filter { $0.status == .available }.map(\.url) ?? []
        sizeParts = [:]
        totalSize = 0
        guard !folders.isEmpty, !isStopped else {
            isCalculatingSize = false
            onChange?()
            return
        }
        isCalculatingSize = true
        onChange?()
        let streams = folders.map { ($0.dialogPath, dataSource.folderSizes(of: $0)) }
        sizeTask = Task { [weak self] in
            await withTaskGroup(of: Void.self) { group in
                for (key, stream) in streams {
                    group.addTask { [weak self] in
                        for await snapshot in stream {
                            guard !Task.isCancelled else { return }
                            await self?.record(snapshot.logicalSize, for: key)
                        }
                    }
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.isCalculatingSize = false
            self.onChange?()
        }
    }

    private func record(_ size: Int64, for key: String) {
        guard !isStopped else { return }
        sizeParts[key] = size
        totalSize = sizeParts.values.reduce(0, +)
        onChange?()
    }

    /// Whether the size walk task is still running (tests: closing stops it).
    public var isSizeWalkActive: Bool { sizeTask != nil && isCalculatingSize }

    // MARK: Edits

    private func edit(_ body: (inout LibraryPropertiesDraft) -> Void) {
        guard var draft else { return }
        body(&draft)
        self.draft = draft
        onChange?()
    }

    /// Adds a folder; `false` when it is included already. The first folder becomes the save
    /// location.
    @discardableResult
    public func addLocation(_ folder: URL) -> Bool {
        guard let draft, !draft.locations.contains(where: { $0.id == folder.dialogPath }) else { return false }
        edit { draft in
            draft.locations.append(LibraryPropertiesDraft.Location(url: folder, status: .available, storedIndex: nil))
            if draft.saveLocationIndex == nil { draft.saveLocationPath = folder.dialogPath }
        }
        startSizes()
        return true
    }

    /// Removes a location (the library then has no save location when it was the save location).
    public func removeLocation(at index: Int) {
        guard let draft, draft.locations.indices.contains(index) else { return }
        edit { draft in
            let removed = draft.locations.remove(at: index)
            if draft.saveLocationPath == removed.id { draft.saveLocationPath = nil }
        }
        startSizes()
    }

    /// Set Save Location.
    public func setSaveLocation(at index: Int) {
        edit { draft in
            guard draft.locations.indices.contains(index) else { return }
            draft.saveLocationPath = draft.locations[index].id
        }
    }

    /// Optimize this library for.
    public func setOptimizeFor(_ value: Library.OptimizeFor) {
        edit { $0.optimizeFor = value }
    }

    /// Shown in navigation pane.
    public func setShowInNavigationPane(_ shown: Bool) {
        edit { $0.showInNavigationPane = shown }
    }

    /// Change library icon… (`nil` = the default icon).
    public func setIcon(_ icon: String?) {
        edit { $0.icon = icon }
    }

    /// The image of a `path:` icon, read off the main actor; `nil` for symbols and unreadable files.
    public func image(forIcon icon: String?) async -> NSImage? {
        guard let icon, icon.hasPrefix("path:") else { return nil }
        guard let data = await dataSource.iconImageData(from: URL(filePath: String(icon.dropFirst(5)))) else { return nil }
        return NSImage(data: data)
    }

    /// Restore Defaults (after its confirmation): the store restores the library's settings and
    /// the window shows them; pending edits are dropped.
    public func restoreDefaults() async {
        await store.restoreLibrarySettings(libraryID)
        await load()
    }

    // MARK: Apply

    /// Writes the draft: removed locations, added locations, the save location, the template,
    /// the navigation-pane flag and the icon. Returns `false` when the library no longer exists.
    @discardableResult
    public func apply() async -> Bool {
        guard let stored, let draft else { return false }
        guard store.library(libraryID) != nil else { return false }
        let kept = Set(draft.locations.compactMap(\.storedIndex))
        for index in stored.locations.indices.reversed() where !kept.contains(index) {
            store.removeLocation(at: index, from: libraryID)
        }
        // The store now holds the kept locations in their order; added folders are appended in
        // the draft's order (the draft only appends), so the save location's final index follows
        // from the draft without comparing paths.
        var finalIndex = 0
        var saveIndex: Int?
        for location in draft.locations {
            let isKept: Bool
            if location.storedIndex != nil {
                isKept = true
            } else {
                isKept = await store.addLocation(location.url, to: libraryID)
            }
            guard isKept else { continue }
            if location.id == draft.saveLocationPath { saveIndex = finalIndex }
            finalIndex += 1
        }
        store.setDefaultSaveLocation(saveIndex, for: libraryID)
        if stored.library.optimizeFor != draft.optimizeFor { store.setOptimizeFor(draft.optimizeFor, for: libraryID) }
        if stored.library.showInNavigationPane != draft.showInNavigationPane { store.setShowInNavigationPane(draft.showInNavigationPane, for: libraryID) }
        if stored.library.icon != draft.icon { store.setIcon(draft.icon, for: libraryID) }
        await load()
        return true
    }
}

// MARK: - Window

/// Library Properties (PANE-164, DEV-108, `file.properties` on a library and `tools.manageLibrary`):
/// "Library locations:" with the save location marked by a check mark, [+] [−] and [Set Save
/// Location], "Optimize this library for:", "Size of files in library:" (summed live), "Shown in
/// navigation pane", [Change Library Icon…] and [Restore Defaults] (asks first), with
/// [Apply] [Cancel] [OK] (D-48).
public final class LibraryPropertiesWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    /// The model.
    public let model: LibraryPropertiesModel
    /// The locations.
    public let tableView = NSTableView()
    /// [+] Add a folder.
    public let addButton: NSButton
    /// [−] Remove the selected folder.
    public let removeButton: NSButton
    /// [Set Save Location].
    public let saveLocationButton: NSButton
    /// "Optimize this library for".
    public let optimizePopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    /// "Size of files in library".
    public let sizeValue = FormGridView.value(width: 240)
    /// "Shown in navigation pane".
    public let shownBox: NSButton
    /// [Change Library Icon…].
    public let changeIconButton: NSButton
    /// [Restore Defaults].
    public let restoreButton: NSButton
    /// [Apply] [Cancel] [OK].
    public let applyButton: NSButton
    public let cancelButton: NSButton
    public let okButton: NSButton
    /// "The library no longer exists."
    public let missingNote = FormGridView.note(loc("properties.library.missing"), width: 400)
    let iconView = NSImageView()
    let nameLabel = NSTextField(labelWithString: "")
    let spinner = NSProgressIndicator()
    private let environment: DialogEnvironment
    private let host: any DialogPresentationHost
    private let folderPicker: FolderPickerDialog
    private let openPanels: any OpenPanelPresenting
    private var isClosing = false
    private var loadTask: Task<Void, Never>?
    private var iconTask: Task<Void, Never>?
    private var shownIcon: String??
    private var shownDraft: LibraryPropertiesDraft??
    /// Called after the window closed (the registry forgets it).
    var onClose: ((LibraryPropertiesWindowController) -> Void)?
    /// The most recent alert (tests answer it).
    public private(set) var currentAlert: AlertDialog?

    /// A window for a library.
    public init(model: LibraryPropertiesModel, environment: DialogEnvironment, host: any DialogPresentationHost, folderPicker: FolderPickerDialog,
                openPanels: any OpenPanelPresenting) {
        self.model = model
        self.environment = environment
        self.host = host
        self.folderPicker = folderPicker
        self.openPanels = openPanels
        addButton = makeButton("", identifier: "library.properties.add", target: nil, action: nil, help: loc("properties.library.addHelp"))
        removeButton = makeButton("", identifier: "library.properties.remove", target: nil, action: nil, help: loc("properties.library.removeHelp"))
        saveLocationButton = makeButton(loc("properties.library.setSaveLocation"), identifier: "library.properties.setSaveLocation", target: nil,
                                        action: nil, help: loc("properties.library.setSaveLocationHelp"))
        shownBox = makeCheckbox(loc("properties.library.shownInNavigationPane"), identifier: "library.properties.shown", target: nil, action: nil)
        changeIconButton = makeButton(loc("properties.library.changeIcon"), identifier: "library.properties.changeIcon", target: nil, action: nil)
        restoreButton = makeButton(loc("properties.library.restoreDefaults"), identifier: "library.properties.restoreDefaults", target: nil, action: nil)
        applyButton = makeButton(loc("properties.button.apply"), identifier: "library.properties.apply", target: nil, action: nil)
        cancelButton = makeButton(loc("dialog.cancel"), identifier: "library.properties.cancel", target: nil, action: nil)
        okButton = makeButton(loc("dialog.ok"), identifier: "library.properties.ok", target: nil, action: nil)
        let window = PropertiesWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 520), styleMask: [.titled, .closable, .miniaturizable],
                                      backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.tabbingMode = .disallowed
        super.init(window: window)
        window.delegate = self
        window.keyHandler = { [weak self] key in
            guard key == .close else { return false }
            self?.requestClose()
            return true
        }
        window.cancelHandler = { [weak self] in self?.cancel() }
        build()
        model.onChange = { [weak self] in self?.refresh() }
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        loadTask?.cancel()
        iconTask?.cancel()
    }

    private func build() {
        let width: CGFloat = 400
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.hideFromAccessibility()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: PropertiesIcons.headerSize).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: PropertiesIcons.headerSize).isActive = true
        nameLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        nameLabel.isSelectable = true
        nameLabel.setAccessibilityIdentifier("library.properties.name")
        let header = FormGridView.row([iconView, nameLabel], spacing: DialogMetrics.spacing)
        header.alignment = .centerY
        let listLabel = NSTextField(labelWithString: loc("properties.library.locations"))
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("location"))
        column.width = width - 4
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 36
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.setAccessibleName(loc("properties.library.locationsSpoken"))
        tableView.setAccessibilityIdentifier("library.properties.locations")
        tableView.dataSource = self
        tableView.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 150).isActive = true
        addButton.image = SymbolCatalog.image("plus", accessibilityDescription: loc("properties.library.addHelp"))
        addButton.bezelStyle = .smallSquare
        addButton.setAccessibleName(loc("properties.library.addHelp"))
        removeButton.image = SymbolCatalog.image("minus", accessibilityDescription: loc("properties.library.removeHelp"))
        removeButton.bezelStyle = .smallSquare
        removeButton.setAccessibleName(loc("properties.library.removeHelp"))
        for button in [addButton, removeButton] { sizeToHitTarget(button) }
        let tools = FormGridView.row([addButton, removeButton, NSView(), saveLocationButton], spacing: 4)
        tools.alignment = .centerY
        tools.translatesAutoresizingMaskIntoConstraints = false
        tools.widthAnchor.constraint(equalToConstant: width).isActive = true
        let form = FormGridView(valueWidth: 240)
        optimizePopUp.addItems(withTitles: Library.OptimizeFor.allCases.map { $0.folderType.title })
        optimizePopUp.setAccessibilityIdentifier("library.properties.optimizeFor")
        form.addRow("optimizeFor", label: loc("properties.library.optimizeFor"), value: optimizePopUp)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibleName(loc("accessibility.properties.calculating"))
        sizeValue.setAccessibilityIdentifier("library.properties.size")
        form.addRow("size", label: loc("properties.library.size"), value: FormGridView.row([sizeValue, spinner], spacing: 6))
        if let label = form.rows["size"]?.labelField {
            sizeValue.setAccessibilityTitleUIElement(label)
            sizeValue.setAccessibleName(form.rows["size"]?.spokenLabel)
        }
        form.addRow("attributes", label: loc("properties.library.attributes"), value: shownBox)
        let lowerButtons = FormGridView.row([changeIconButton, restoreButton])
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.addView(applyButton, in: .trailing)
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(okButton, in: .trailing)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: width).isActive = true
        for button in [applyButton, cancelButton, okButton] {
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: DialogMetrics.minimumButtonWidth).isActive = true
        }
        okButton.keyEquivalent = "\r"
        cancelButton.keyEquivalent = "\u{1b}"
        let stack = NSStackView(views: [header, listLabel, scroll, tools, form, lowerButtons, missingNote, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: header)
        stack.setCustomSpacing(4, after: scroll)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: tools)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: form)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: lowerButtons)
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        for (control, action) in [(addButton, #selector(addPressed(_:))), (removeButton, #selector(removePressed(_:))),
                                  (saveLocationButton, #selector(setSaveLocationPressed(_:))), (shownBox, #selector(shownToggled(_:))),
                                  (changeIconButton, #selector(changeIconPressed(_:))), (restoreButton, #selector(restorePressed(_:))),
                                  (applyButton, #selector(applyPressed(_:))), (cancelButton, #selector(cancelPressed(_:))),
                                  (okButton, #selector(okPressed(_:)))] {
            control.target = self
            control.action = action
        }
        optimizePopUp.target = self
        optimizePopUp.action = #selector(optimizeChosen(_:))
        window?.contentView = stack
        window?.setContentSize(stack.fittingSize)
        window?.initialFirstResponder = tableView
    }

    // MARK: Presenting

    /// Loads the library and shows the window.
    public func present() {
        guard let window else { return }
        host.present(window, placement: .window)
        loadTask = Task { [weak self] in await self?.model.load() }
    }

    /// The load in flight (tests).
    public var pendingLoad: Task<Void, Never>? { loadTask }

    // MARK: Updating

    private var locations: [LibraryPropertiesDraft.Location] { model.draft?.locations ?? [] }

    func refresh() {
        let name = model.name
        let title = loc("properties.title \(name)")
        window?.title = title
        window?.setAccessibilityTitle(title)
        nameLabel.stringValue = name
        updateIcon()
        // Size updates arrive up to ten times a second; the list reloads only when the draft changed.
        if shownDraft != .some(model.draft) {
            shownDraft = .some(model.draft)
            let selected = tableView.selectedRow
            tableView.reloadData()
            if locations.indices.contains(selected) {
                tableView.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
            } else if !locations.isEmpty {
                tableView.selectRowIndexes(IndexSet(integer: min(max(0, selected), locations.count - 1)), byExtendingSelection: false)
            }
        }
        let exists = model.draft != nil
        if let draft = model.draft {
            optimizePopUp.selectItem(at: Library.OptimizeFor.allCases.firstIndex(of: draft.optimizeFor) ?? 0)
            shownBox.state = draft.showInNavigationPane ? .on : .off
        }
        let sizes = environment.formatter.sizes
        sizeValue.stringValue = model.isCalculatingSize && model.totalSize == 0 ? SizeFormatter.calculatingText : sizes.detailedString(fromByteCount: model.totalSize)
        if model.isCalculatingSize { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        missingNote.isHidden = exists || loadTask == nil
        for control in [addButton, optimizePopUp, shownBox, changeIconButton, restoreButton, okButton] as [NSControl] { control.isEnabled = exists }
        updateSelectionButtons()
        applyButton.isEnabled = model.hasChanges
    }

    /// The library's icon: its symbol, or the chosen image file (read off the main actor).
    private func updateIcon() {
        let icon = model.draft?.icon
        guard shownIcon != .some(icon) else { return }
        shownIcon = .some(icon)
        let symbol = icon.flatMap { $0.hasPrefix("path:") ? nil : $0 } ?? LibraryIconSheet.defaultSymbol(of: model.stored?.library)
        iconView.image = SymbolCatalog.image(symbol, accessibilityDescription: nil, pointSize: 24)
        iconTask?.cancel()
        guard icon?.hasPrefix("path:") == true else { return }
        iconTask = Task { [weak self] in
            guard let image = await self?.model.image(forIcon: icon), !Task.isCancelled else { return }
            self?.iconView.image = image
        }
    }

    private func updateSelectionButtons() {
        let row = tableView.selectedRow
        removeButton.isEnabled = locations.indices.contains(row)
        saveLocationButton.isEnabled = locations.indices.contains(row) && model.draft?.saveLocationIndex != row && locations[row].status == .available
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { locations.count }

    public func tableViewSelectionDidChange(_ notification: Notification) { updateSelectionButtons() }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let location = locations[row]
        let isSave = model.draft?.saveLocationIndex == row
        let check = NSImageView(image: SymbolCatalog.image("checkmark", accessibilityDescription: nil))
        check.contentTintColor = .controlAccentColor
        check.alphaValue = isSave ? 1 : 0
        check.hideFromAccessibility()
        check.translatesAutoresizingMaskIntoConstraints = false
        check.widthAnchor.constraint(equalToConstant: 14).isActive = true
        let folder = NSImageView(image: SymbolCatalog.image(location.status == .available ? "folder" : "folder.badge.questionmark", accessibilityDescription: nil))
        folder.hideFromAccessibility()
        let name = NSTextField(labelWithString: FileNameCodec.displayName(of: location.url))
        name.lineBreakMode = .byTruncatingTail
        let path = NSTextField(labelWithString: location.status == .available ? location.url.dialogPath
                               : loc("properties.library.unavailable \(location.url.dialogPath)"))
        path.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        path.textColor = .secondaryLabelColor
        path.lineBreakMode = .byTruncatingMiddle
        let texts = FormGridView.column([name, path], spacing: 0)
        let cell = FormGridView.row([check, folder, texts], spacing: 6)
        cell.alignment = .centerY
        cell.setAccessibilityElement(true)
        cell.setAccessibilityRole(.staticText)
        var spoken = "\(name.stringValue), \(path.stringValue)"
        if isSave { spoken += ", " + loc("properties.library.saveLocationSpoken") } // lint:allow VoiceOver label: the name, then its state
        cell.setAccessibleName(spoken)
        return cell
    }

    // MARK: Actions

    /// [+]: a folder from the folder picker.
    @objc private func addPressed(_ sender: Any?) {
        guard let window else { return }
        Task {
            let request = FolderPickerRequest(purpose: .newLibraryLocation, initialFolder: model.app.homeDirectory)
            guard let folder = await folderPicker.chooseFolder(request, placement: .sheet(parent: window), itemName: model.name) else { return }
            if !model.addLocation(folder) { environment.reportRefusal(loc("properties.library.alreadyIncluded")) }
        }
    }

    @objc private func removePressed(_ sender: Any?) {
        model.removeLocation(at: tableView.selectedRow)
    }

    @objc private func setSaveLocationPressed(_ sender: Any?) {
        model.setSaveLocation(at: tableView.selectedRow)
    }

    @objc private func optimizeChosen(_ sender: NSPopUpButton) {
        let values = Library.OptimizeFor.allCases
        model.setOptimizeFor(values[max(0, min(values.count - 1, sender.indexOfSelectedItem))])
    }

    @objc private func shownToggled(_ sender: NSButton) {
        model.setShowInNavigationPane(sender.state == .on)
    }

    /// Change Library Icon…: a symbol or an image file.
    @objc private func changeIconPressed(_ sender: Any?) {
        guard let window else { return }
        Task {
            let model = model
            let sheet = LibraryIconSheet(current: model.draft?.icon, defaultSymbol: LibraryIconSheet.defaultSymbol(of: model.stored?.library),
                                         openPanels: openPanels, loadImage: { await model.image(forIcon: $0) })
            guard let choice = await sheet.run(host: host, placement: .sheet(parent: window)) else { return }
            model.setIcon(choice.icon)
        }
    }

    /// Restore Defaults: asks first (D-10), then restores the library's settings.
    @objc private func restorePressed(_ sender: Any?) {
        Task {
            let content = AlertContent(message: loc("properties.library.restoreQuestion \(model.name)"),
                                       informativeText: loc("properties.library.restoreInformative"), style: .warning, buttons: [
                                           DialogButtonSpec(id: "restore", title: loc("properties.library.restoreDefaults"), role: .default),
                                           DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
                                       ])
            guard await runAlert(content).buttonID == "restore" else { return }
            await model.restoreDefaults()
            environment.announce(loc("properties.library.restored"), .medium)
        }
    }

    @objc private func applyPressed(_ sender: Any?) {
        Task { await apply() }
    }

    @objc private func cancelPressed(_ sender: Any?) {
        cancel()
    }

    @objc private func okPressed(_ sender: Any?) {
        Task { await ok() }
    }

    /// Apply: writes the edits and keeps the window open.
    public func apply() async {
        guard model.hasChanges else { return }
        if await model.apply() { environment.announce(loc("accessibility.properties.changesApplied"), .medium) }
    }

    /// OK: applies and closes.
    public func ok() async {
        if model.hasChanges { await model.apply() }
        close(discarding: true)
    }

    /// Cancel: discards the edits and closes.
    public func cancel() {
        close(discarding: true)
    }

    /// ⌘W and the close button: asks "Discard changes?" with pending edits.
    public func requestClose() {
        guard model.hasChanges else {
            close(discarding: true)
            return
        }
        Task {
            let content = AlertContent(message: loc("properties.discard.message"), informativeText: loc("properties.discard.informative \(model.name)"),
                                       style: .warning, buttons: [
                                           DialogButtonSpec(id: "apply", title: loc("properties.button.apply"), role: .default),
                                           DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
                                           DialogButtonSpec(id: "discard", title: loc("properties.discard.button"), role: .destructive),
                                       ])
            switch await runAlert(content).buttonID {
            case "apply": await ok()
            case "discard": close(discarding: true)
            default: break
            }
        }
    }

    private func close(discarding: Bool) {
        guard !isClosing else { return }
        isClosing = true
        model.stop()
        if let window {
            host.dismiss(window)
            window.orderOut(nil)
        }
        onClose?(self)
    }

    /// Whether the window was closed.
    public var isClosed: Bool { isClosing }

    public func windowShouldClose(_ sender: NSWindow) -> Bool {
        requestClose()
        return false
    }

    private func runAlert(_ content: AlertContent) async -> AlertResult {
        let placement: DialogPlacement = window.map { .sheet(parent: $0) } ?? .applicationModal
        return await AlertRunner.run(content, accessoryView: nil, environment: environment, host: host, placement: placement) { [weak self] alert in
            self?.currentAlert = alert
        }
    }
}

// MARK: - Library icon

/// Change Library Icon (`tools.changeLibraryIcon`): an SF Symbol from a curated list or an image
/// file, with [Restore Default]. The library store keeps the symbol name or `path:<file>`.
final class LibraryIconSheet: NSObject {
    /// The choice: `icon == nil` restores the default.
    struct Choice: Hashable {
        var icon: String?
    }

    /// Symbols offered for libraries.
    static let symbolNames = ["books.vertical", "doc", "doc.text", "music.note", "photo", "photo.on.rectangle", "film", "camera", "folder",
                              "briefcase", "graduationcap", "hammer", "paintpalette", "gamecontroller", "star", "heart", "house", "archivebox",
                              "tray.full", "globe"]

    /// The default symbol of a library (its default library's symbol, else `books.vertical`).
    static func defaultSymbol(of library: Library?) -> String {
        guard let library else { return "books.vertical" }
        return LibraryStore.DefaultLibrary(id: library.id)?.symbolName ?? "books.vertical"
    }

    let window: DialogWindow
    let symbolPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let preview = NSImageView()
    let chooseImageButton: NSButton
    let restoreButton: NSButton
    let okButton: DialogButton
    let cancelButton: DialogButton
    private(set) var icon: String?
    private let defaultSymbol: String
    private let openPanels: any OpenPanelPresenting
    private let loadImage: (String?) async -> NSImage?
    private var session: DialogSession<Choice?>?
    private var previewTask: Task<Void, Never>?

    init(current: String?, defaultSymbol: String, openPanels: any OpenPanelPresenting, loadImage: @escaping (String?) async -> NSImage?) {
        icon = current
        self.defaultSymbol = defaultSymbol
        self.openPanels = openPanels
        self.loadImage = loadImage
        chooseImageButton = makeButton(loc("properties.icon.chooseImage"), identifier: "library.icon.chooseImage", target: nil, action: nil)
        restoreButton = makeButton(loc("properties.customize.restoreDefault"), identifier: "library.icon.restore", target: nil, action: nil)
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let heading = FormGridView.heading(loc("properties.library.iconTitle"))
        for name in Self.symbolNames {
            symbolPopUp.addItem(withTitle: name)
            symbolPopUp.lastItem?.setVisibleImage(SymbolCatalog.image(name, accessibilityDescription: nil))
        }
        symbolPopUp.setAccessibleName(loc("properties.icon.symbol"))
        symbolPopUp.setAccessibilityIdentifier("library.icon.symbol")
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.setAccessibleName(loc("properties.icon.preview"))
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.widthAnchor.constraint(equalToConstant: 64).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let controls = FormGridView.column([symbolPopUp, chooseImageButton, restoreButton], spacing: DialogMetrics.spacing)
        let body = FormGridView.row([preview, controls], spacing: DialogMetrics.groupSpacing)
        body.alignment = .top
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(okButton, in: .trailing)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: 320).isActive = true
        let stack = NSStackView(views: [heading, body, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.groupSpacing
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        window = DialogWindow(contentView: stack, title: loc("properties.library.iconTitle"))
        window.cancelButton = cancelButton
        super.init()
        for (control, action) in [(symbolPopUp as NSControl, #selector(symbolChosen(_:))), (chooseImageButton, #selector(chooseImage(_:))),
                                  (restoreButton, #selector(restoreDefault(_:))), (okButton, #selector(okPressed(_:))),
                                  (cancelButton, #selector(cancelPressed(_:)))] {
            control.target = self
            control.action = action
        }
        let shown = current.flatMap { $0.hasPrefix("path:") ? nil : $0 } ?? defaultSymbol
        symbolPopUp.selectItem(withTitle: shown)
        updatePreview()
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = symbolPopUp
    }

    /// Shows the sheet; `nil` when cancelled.
    func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> Choice? {
        let session = DialogSession<Choice?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    isolated deinit {
        previewTask?.cancel()
    }

    private func updatePreview() {
        previewTask?.cancel()
        let icon = icon
        guard let icon, icon.hasPrefix("path:") else {
            preview.image = SymbolCatalog.image(icon ?? defaultSymbol, accessibilityDescription: nil, pointSize: 40)
            return
        }
        preview.image = SymbolCatalog.image(defaultSymbol, accessibilityDescription: nil, pointSize: 40)
        previewTask = Task { [weak self] in
            guard let image = await self?.loadImage(icon), !Task.isCancelled else { return }
            self?.preview.image = image
        }
    }

    @objc func symbolChosen(_ sender: Any?) {
        guard let title = symbolPopUp.titleOfSelectedItem else { return }
        icon = title == defaultSymbol ? nil : title
        updatePreview()
    }

    @objc private func chooseImage(_ sender: Any?) {
        Task {
            guard let url = await openPanels.chooseItem(for: .image, prompt: nil, parent: window) else { return }
            icon = "path:" + url.path(percentEncoded: false)
            updatePreview()
        }
    }

    @objc private func restoreDefault(_ sender: Any?) {
        icon = nil
        symbolPopUp.selectItem(withTitle: defaultSymbol)
        updatePreview()
    }

    @objc func okPressed(_ sender: Any?) {
        session?.finish(Choice(icon: icon))
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}
