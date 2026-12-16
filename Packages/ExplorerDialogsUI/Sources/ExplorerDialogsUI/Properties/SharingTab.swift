import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerSystem
import Foundation

/// Properties ▸ Sharing of folders and volume roots (PANE-137, PANE-152, DEV-056): "Network
/// File and Folder Sharing" with the state ("Shared" / "Not Shared") and the network path
/// `smb://<LocalHostName>.local/<share>` with a copy button, [Share…] (choose people and a
/// permission level, applied to the folder's permissions like Finder's File Sharing) and
/// [Advanced Sharing…] ("Share this folder" and the share name). When File Sharing is off the tab
/// says so and offers [Open Sharing Settings…]. Sharing changes are applied at once, like
/// Windows: adding or removing a share asks for administrator authentication.
final class SharingTab: NSObject, PropertiesTabContent {
    let tabID = PropertiesTabID.sharing
    var title: String { loc("properties.tab.sharing") }
    let contentView: NSView
    var preferredFirstResponder: NSView? { shareButton }
    let context: PropertiesContext
    var model: PropertiesModel { context.model }

    /// The loaded state, `nil` while loading.
    private(set) var state: FolderSharingState?
    let iconView = NSImageView()
    let nameValue = NSTextField(labelWithString: "")
    let statusValue = NSTextField(labelWithString: "")
    let pathLabel = FormGridView.label(loc("properties.sharing.networkPath"))
    let pathValue = FormGridView.value(width: 300)
    let copyButton = NSButton()
    let shareButton: NSButton
    let advancedButton: NSButton
    let advancedText = FormGridView.note(loc("properties.sharing.advancedText"), width: 380)
    let offNote = FormGridView.note(loc("properties.sharing.fileSharingOff"), width: 380)
    let settingsButton: NSButton
    let spinner = NSProgressIndicator()
    private let pathRow: NSStackView
    private let offRow: NSStackView
    private var loadTask: Task<Void, Never>?
    private var actionTask: Task<Void, Never>?

    /// System Settings ▸ General ▸ Sharing.
    static let sharingSettingsURL = FileSharingService.settingsURL

    init(context: PropertiesContext) {
        self.context = context
        shareButton = makeButton(loc("properties.sharing.share"), identifier: "properties.sharing.share", target: nil, action: nil,
                                 help: loc("properties.sharing.shareHelp"))
        advancedButton = makeButton(loc("properties.sharing.advanced"), identifier: "properties.sharing.advanced", target: nil, action: nil)
        settingsButton = makeButton(loc("properties.sharing.openSettings"), identifier: "properties.sharing.openSettings", target: nil, action: nil)
        let heading = FormGridView.heading(loc("properties.sharing.heading"))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.hideFromAccessibility()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: PropertiesIcons.headerSize).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: PropertiesIcons.headerSize).isActive = true
        nameValue.isSelectable = true
        nameValue.lineBreakMode = .byTruncatingMiddle
        nameValue.setAccessibilityIdentifier("properties.sharing.name")
        statusValue.textColor = .secondaryLabelColor
        statusValue.setAccessibilityIdentifier("properties.sharing.status")
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibleName(loc("properties.sharing.checking"))
        let names = FormGridView.column([nameValue, FormGridView.row([statusValue, spinner], spacing: 6)], spacing: 2)
        let header = FormGridView.row([iconView, names], spacing: DialogMetrics.spacing)
        header.alignment = .centerY
        pathValue.setAccessibilityIdentifier("properties.sharing.path")
        pathValue.setAccessibilityTitleUIElement(pathLabel)
        pathValue.setAccessibleName(loc("properties.sharing.networkPathSpoken"))
        copyButton.bezelStyle = .inline
        copyButton.isBordered = false
        copyButton.image = SymbolCatalog.image("doc.on.doc", accessibilityDescription: loc("properties.sharing.copyPath"))
        copyButton.imagePosition = .imageOnly
        copyButton.toolTip = loc("properties.sharing.copyPath")
        copyButton.setAccessibleName(loc("properties.sharing.copyPath"))
        sizeToHitTarget(copyButton, edge: Metrics.minimumHitTarget)
        copyButton.setAccessibilityIdentifier("properties.sharing.copy")
        pathRow = FormGridView.row([pathLabel, pathValue, copyButton], spacing: 6)
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.widthAnchor.constraint(equalToConstant: 380).isActive = true
        let advancedHeading = FormGridView.heading(loc("properties.sharing.advancedHeading"))
        let warning = NSImageView(image: SymbolCatalog.image("exclamationmark.triangle.fill", accessibilityDescription: nil))
        warning.contentTintColor = .systemYellow
        warning.hideFromAccessibility()
        offRow = FormGridView.row([warning, FormGridView.column([offNote, settingsButton], spacing: DialogMetrics.spacing)], spacing: DialogMetrics.spacing)
        offRow.alignment = .top
        let stack = NSStackView(views: [heading, header, pathRow, shareButton, separator, advancedHeading, advancedText, advancedButton, offRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: shareButton)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: separator)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: advancedButton)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView = stack
        super.init()
        for (button, action) in [(copyButton, #selector(copyPath(_:))), (shareButton, #selector(sharePressed(_:))),
                                 (advancedButton, #selector(advancedPressed(_:))), (settingsButton, #selector(openSettings(_:)))] {
            button.target = self
            button.action = action
        }
        refresh()
        load()
    }

    isolated deinit {
        loadTask?.cancel()
        actionTask?.cancel()
    }

    /// The shared folder: the item, or the mount point of a volume.
    var folder: URL? { model.entry?.volume?.mountPoint ?? model.entry?.url }

    /// The load or action in flight (tests await it).
    var pendingWork: Task<Void, Never>? { actionTask ?? loadTask }

    private func load() {
        loadTask?.cancel()
        guard let folder else { return }
        let dataSource = context.dataSource
        spinner.startAnimation(nil)
        loadTask = Task { [weak self] in
            let state = await dataSource.sharingState(of: folder)
            guard !Task.isCancelled, let self else { return }
            self.state = state
            self.spinner.stopAnimation(nil)
            self.refresh()
            self.context.contentDidLoad()
        }
    }

    func modelDidChange(_ change: PropertiesModel.Change) {
        switch change {
        case .identity: load()
        case .entries, .applying: refresh()
        case .changes, .sizes: break
        }
    }

    func commitEditing() {}

    func refresh() {
        let entry = model.entry
        if let entry {
            iconView.image = PropertiesIcons.typeIcon(for: entry, pointSize: PropertiesIcons.headerSize)
            nameValue.stringValue = entry.volume.map { VolumeNaming.displayName(for: $0) } ?? entry.displayName
        }
        if let state {
            statusValue.stringValue = state.isShared ? loc("properties.sharing.shared") : loc("properties.sharing.notShared")
            let path = state.networkPath?.absoluteString
            pathValue.stringValue = path ?? ""
            pathRow.isHidden = path == nil
            offRow.isHidden = state.isFileSharingOn
        } else {
            statusValue.stringValue = loc("properties.sharing.checking")
            pathRow.isHidden = true
            offRow.isHidden = true
        }
        statusValue.setAccessibleName(loc("properties.sharing.statusSpoken \(statusValue.stringValue)"))
        let enabled = model.canApply && state != nil && actionTask == nil
        // Share… edits the folder's permissions, so it needs them readable.
        shareButton.isEnabled = enabled && model.entry?.attributes != nil
        advancedButton.isEnabled = enabled
    }

    // MARK: Actions

    /// Copies the network path.
    @objc func copyPath(_ sender: Any?) {
        guard let path = state?.networkPath?.absoluteString else { return }
        let pasteboard = context.environment.pasteboard
        pasteboard.clearContents()
        pasteboard.setString(path, forType: .string)
        context.environment.announce(loc("accessibility.properties.pathCopied"), .medium)
    }

    @objc private func openSettings(_ sender: Any?) {
        context.openURL(Self.sharingSettingsURL)
    }

    /// Advanced Sharing…: "Share this folder" and the share name (`share.advancedSharing`).
    @objc private func advancedPressed(_ sender: Any?) {
        guard let folder, let state else { return }
        let defaultName = state.sharePoint?.name ?? FileNameCodec.displayName(of: folder)
        let sheet = AdvancedSharingSheet(isShared: state.isShared, shareName: defaultName)
        run { [weak self] in
            guard let self, let result = await sheet.run(host: self.context.host, placement: self.context.sheetPlacement) else { return }
            await self.applyAdvanced(result, to: folder, current: state)
        }
    }

    /// Writes the Advanced Sharing choice: share, stop sharing, or rename the share.
    func applyAdvanced(_ result: AdvancedSharingSheet.Result, to folder: URL, current: FolderSharingState) async {
        let name = result.shareName.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch (result.shares, current.sharePoint) {
            case (true, nil):
                try await context.dataSource.share(folder, name: name)
            case (true, let point?) where point.name != name:
                try await context.dataSource.stopSharing(folder)
                try await context.dataSource.share(folder, name: name)
            case (false, _?):
                try await context.dataSource.stopSharing(folder)
            default:
                return
            }
        } catch {
            await report(error)
        }
        await reloadNow(folder)
    }

    /// Share…: choose people and their permission level (`share.specificPeople`). The chosen
    /// permissions are written as one permissions job, and the folder is shared when it isn't.
    @objc private func sharePressed(_ sender: Any?) {
        guard let folder, let state, let attributes = model.entry?.attributes else { return }
        let dataSource = context.dataSource
        run { [weak self] in
            let entries = await dataSource.accessControlEntries(of: folder)
            let accounts = await dataSource.accounts()
            guard let self else { return }
            var names: [PermissionPrincipal: String] = [:]
            for account in accounts.users + accounts.groups { names[account.principal] = account.name }
            let security = SecurityEditState(isDirectory: true, mode: attributes.mode, ownerName: attributes.ownerName, groupName: attributes.groupName,
                                             entries: entries.map(\.entry), principalNames: names)
            let sheet = ShareWithPeopleSheet(folderName: self.nameValue.stringValue, state: security, accounts: accounts, host: self.context.host)
            guard let edited = await sheet.run(placement: self.context.sheetPlacement) else { return }
            await self.share(folder, permissions: edited.changes, current: state)
        }
    }

    /// Applies Share…: the permission changes, then the share itself.
    func share(_ folder: URL, permissions: [PermissionChange], current: FolderSharingState) async {
        if !permissions.isEmpty {
            let center = model.app.operations
            if let id = await center.submit(.setPermissions(targets: [folder], operation: .change(permissions, recursive: false)),
                                            origin: OperationOrigin(selectsResults: false), checksDestination: false) {
                _ = await center.completion(of: id)
            }
        }
        if !current.isShared {
            do {
                try await context.dataSource.share(folder, name: FileNameCodec.displayName(of: folder))
            } catch {
                await report(error)
            }
        }
        await model.load()
        await reloadNow(folder)
    }

    private func reloadNow(_ folder: URL) async {
        state = await context.dataSource.sharingState(of: folder)
        refresh()
    }

    private func report(_ error: any Error) async {
        let explorerError = error as? ExplorerError
        if explorerError?.kind == .cancelled { return }
        let message = explorerError?.message ?? error.localizedDescription
        _ = await model.runAlert(AlertContent(message: loc("properties.sharing.failed"), informativeText: message, style: .warning,
                                              buttons: [DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default)], playsAlertSound: true))
    }

    /// Runs one action at a time; the buttons are disabled meanwhile.
    private func run(_ body: @escaping @MainActor () async -> Void) {
        guard actionTask == nil else { return }
        actionTask = Task { [weak self] in
            await body()
            self?.actionTask = nil
            self?.refresh()
        }
        refresh()
    }
}

// MARK: - Advanced Sharing

/// "Advanced Sharing" (`share.advancedSharing`, PANE-137): [x] Share this folder and the share
/// name. OK returns the choice; the Sharing tab writes it.
final class AdvancedSharingSheet: NSObject, NSTextFieldDelegate {
    /// The choice.
    struct Result: Hashable, Sendable {
        var shares: Bool
        var shareName: String
    }

    let window: DialogWindow
    let shareBox: NSButton
    let nameField = NSTextField()
    let nameLabel = FormGridView.label(loc("properties.sharing.shareName"))
    let note = FormGridView.note(loc("properties.sharing.adminNote"), width: 340)
    let okButton: DialogButton
    let cancelButton: DialogButton
    private var session: DialogSession<Result?>?

    init(isShared: Bool, shareName: String) {
        shareBox = makeCheckbox(loc("properties.sharing.shareThisFolder"), identifier: "properties.sharing.shareThisFolder", target: nil, action: nil)
        okButton = DialogButton(spec: DialogButtonSpec(id: "ok", title: loc("dialog.ok"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let heading = FormGridView.heading(loc("properties.sharing.advancedTitle"))
        let cell = FileNameTextFieldCell(textCell: shareName)
        cell.isEditable = true
        cell.isBezeled = true
        cell.isScrollable = true
        cell.wraps = false
        nameField.cell = cell
        nameField.bezelStyle = .roundedBezel
        nameField.stringValue = shareName
        nameField.setAccessibilityIdentifier("properties.sharing.shareNameField")
        nameField.setAccessibilityTitleUIElement(nameLabel)
        nameField.setAccessibleName(loc("properties.sharing.shareNameSpoken"))
        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.widthAnchor.constraint(equalToConstant: 240).isActive = true
        let nameRow = FormGridView.row([nameLabel, nameField], spacing: 6)
        let settings = FormGridView.column([nameRow], spacing: DialogMetrics.spacing)
        settings.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 0)
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(okButton, in: .trailing)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: 340).isActive = true
        let stack = NSStackView(views: [heading, shareBox, settings, note, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: note)
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        window = DialogWindow(contentView: stack, title: loc("properties.sharing.advancedTitle"))
        window.cancelButton = cancelButton
        super.init()
        shareBox.state = isShared ? .on : .off
        shareBox.target = self
        shareBox.action = #selector(shareToggled(_:))
        nameField.delegate = self
        okButton.target = self
        okButton.action = #selector(okPressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        updateEnabled()
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = shareBox
    }

    /// Shows the sheet; `nil` when cancelled.
    func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> Result? {
        let session = DialogSession<Result?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    private var trimmedName: String { nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }

    func updateEnabled() {
        let shares = shareBox.state == .on
        nameField.isEnabled = shares
        nameLabel.textColor = shares ? .secondaryLabelColor : .disabledControlTextColor
        okButton.isEnabled = !shares || !trimmedName.isEmpty
    }

    @objc private func shareToggled(_ sender: Any?) { updateEnabled() }

    func controlTextDidChange(_ obj: Notification) { updateEnabled() }

    @objc func okPressed(_ sender: Any?) {
        guard okButton.isEnabled else { return }
        session?.finish(Result(shares: shareBox.state == .on, shareName: trimmedName))
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

// MARK: - Share with people

/// "Network access: Choose people to share with" (`share.specificPeople`, PANE-137): the owner,
/// everyone and the users and groups of the folder's ACL with a permission level (Read, Read &
/// Write; everyone also No Access), [+] adds a person through the account picker and [−]
/// removes one. [Share] returns the edits as ``PermissionChange``s.
final class ShareWithPeopleSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// The levels offered for a person (Windows: Read, Read/Write).
    static let levels: [FinderPrivilege] = [.readOnly, .readWrite]
    /// The levels offered for everyone.
    static let everyoneLevels: [FinderPrivilege] = [.readOnly, .readWrite, .noAccess]

    let window: DialogWindow
    let tableView = NSTableView()
    let addButton: NSButton
    let removeButton: NSButton
    let shareButton: DialogButton
    let cancelButton: DialogButton
    let note = FormGridView.note(loc("properties.sharing.peopleNote"), width: 400)
    /// The edited permissions.
    private(set) var state: SecurityEditState
    private let accounts: PropertiesAccounts
    private let host: any DialogPresentationHost
    private var session: DialogSession<SecurityEditState?>?

    init(folderName: String, state: SecurityEditState, accounts: PropertiesAccounts, host: any DialogPresentationHost) {
        self.state = state
        self.accounts = accounts
        self.host = host
        addButton = makeButton("", identifier: "properties.sharing.people.add", target: nil, action: nil, help: loc("properties.security.addHelp"))
        removeButton = makeButton("", identifier: "properties.sharing.people.remove", target: nil, action: nil, help: loc("properties.security.removeHelp"))
        shareButton = DialogButton(spec: DialogButtonSpec(id: "share", title: loc("properties.sharing.people.share"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let heading = FormGridView.heading(loc("properties.sharing.people.title"))
        let intro = FormGridView.note(loc("properties.sharing.people.intro \(folderName)"), width: 400)
        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = loc("properties.security.column.name")
        nameColumn.width = 220
        let levelColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("level"))
        levelColumn.title = loc("properties.sharing.people.level")
        levelColumn.width = 160
        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(levelColumn)
        tableView.rowHeight = 24
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.setAccessibleName(loc("properties.sharing.people.listSpoken"))
        tableView.setAccessibilityIdentifier("properties.sharing.people.list")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 400).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 160).isActive = true
        addButton.image = SymbolCatalog.image("plus", accessibilityDescription: loc("properties.security.addHelp"))
        addButton.bezelStyle = .smallSquare
        addButton.setAccessibleName(loc("properties.security.addHelp"))
        removeButton.image = SymbolCatalog.image("minus", accessibilityDescription: loc("properties.security.removeHelp"))
        removeButton.bezelStyle = .smallSquare
        removeButton.setAccessibleName(loc("properties.security.removeHelp"))
        for button in [addButton, removeButton] { sizeToHitTarget(button) }
        let tools = FormGridView.row([addButton, removeButton], spacing: 4)
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(shareButton, in: .trailing)
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: 400).isActive = true
        let stack = NSStackView(views: [heading, intro, scroll, tools, note, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.setCustomSpacing(4, after: scroll)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: note)
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        window = DialogWindow(contentView: stack, title: loc("properties.sharing.people.title"))
        window.cancelButton = cancelButton
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        for (button, action) in [(addButton, #selector(addPressed(_:))), (removeButton, #selector(removePressed(_:))),
                                 (shareButton as NSButton, #selector(sharePressed(_:))), (cancelButton as NSButton, #selector(cancelPressed(_:)))] {
            button.target = self
            button.action = action
        }
        reload()
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = tableView
    }

    private var placement: DialogPlacement = .applicationModal

    /// Shows the sheet; the edited permissions, or `nil` when cancelled.
    func run(placement: DialogPlacement) async -> SecurityEditState? {
        self.placement = placement
        let session = DialogSession<SecurityEditState?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    /// The rows: the owner, everyone and the ACL principals (the group row is Finder's own).
    var rows: [SecurityRow] {
        state.rows.filter { row in
            switch row.role {
            case .owner, .everyone, .accessControlEntry: true
            case .group: false
            }
        }
    }

    private var selectedRow: SecurityRow? {
        rows.indices.contains(tableView.selectedRow) ? rows[tableView.selectedRow] : nil
    }

    func reload() {
        let selected = selectedRow?.id
        tableView.reloadData()
        if let selected, let index = rows.firstIndex(where: { $0.id == selected }) {
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
        updateButtons()
    }

    private func updateButtons() {
        removeButton.isEnabled = selectedRow?.isRemovable ?? false
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
        let row = rows[index]
        if tableColumn?.identifier.rawValue == "level" {
            if row.role == .owner {
                let owner = NSTextField(labelWithString: loc("properties.sharing.people.owner"))
                owner.textColor = .secondaryLabelColor
                owner.setAccessibleName(loc("properties.sharing.people.levelSpoken \(row.name) \(owner.stringValue)"))
                return owner
            }
            let levels = row.role == .everyone ? Self.everyoneLevels : Self.levels
            let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
            popUp.controlSize = .small
            popUp.addItems(withTitles: levels.map(\.sharingTitle))
            let current = levels.firstIndex(of: row.privilege) ?? levels.firstIndex(of: row.privilege == .writeOnly ? .readWrite : .readOnly) ?? 0
            popUp.selectItem(at: current)
            popUp.tag = index
            popUp.target = self
            popUp.action = #selector(levelChosen(_:))
            popUp.setAccessibleName(loc("properties.sharing.people.levelSpoken \(row.name) \(levels[current].sharingTitle)"))
            popUp.setAccessibilityIdentifier("properties.sharing.people.level.\(row.id)")
            return popUp
        }
        let symbol = row.principal?.kind == .group || row.role == .everyone ? "person.2" : "person"
        let image = NSImageView(image: SymbolCatalog.image(symbol, accessibilityDescription: nil))
        image.hideFromAccessibility()
        let text = NSTextField(labelWithString: row.name)
        text.lineBreakMode = .byTruncatingTail
        let cell = FormGridView.row([image, text], spacing: 6)
        cell.alignment = .centerY
        return cell
    }

    @objc private func levelChosen(_ sender: NSPopUpButton) {
        guard rows.indices.contains(sender.tag) else { return }
        let row = rows[sender.tag]
        let levels = row.role == .everyone ? Self.everyoneLevels : Self.levels
        setLevel(levels[max(0, sender.indexOfSelectedItem)], for: row)
    }

    /// Sets a person's level.
    func setLevel(_ level: FinderPrivilege, for row: SecurityRow) {
        state.setPrivilege(level, for: row)
        reload()
    }

    /// Adds a person with Read.
    func add(_ account: PropertiesAccount) {
        state.add(account.principal, name: account.name)
        reload()
        if let index = rows.firstIndex(where: { $0.principal == account.principal }) {
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
    }

    @objc private func addPressed(_ sender: Any?) {
        Task {
            let picker = PrincipalPickerSheet(accounts: accounts)
            guard let account = await picker.run(host: host, placement: .sheet(parent: window)) else { return }
            add(account)
        }
    }

    @objc private func removePressed(_ sender: Any?) {
        guard let row = selectedRow, row.isRemovable else { return }
        state.remove(row)
        reload()
    }

    @objc func sharePressed(_ sender: Any?) {
        session?.finish(state)
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }
}

extension FinderPrivilege {
    /// The Windows sharing level title ("Read", "Read/Write", "No Access").
    var sharingTitle: String {
        switch self {
        case .readOnly: loc("properties.sharing.level.read")
        case .readWrite: loc("properties.sharing.level.readWrite")
        case .writeOnly: loc("properties.sharing.level.write")
        case .noAccess: loc("properties.sharing.level.noAccess")
        }
    }
}
