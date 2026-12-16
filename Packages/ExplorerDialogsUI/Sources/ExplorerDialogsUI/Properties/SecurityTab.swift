import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import Foundation

/// Properties ▸ Security (PANE-120, PANE-121, DEV-157, DEV-158): Finder's Sharing & Permissions
/// table (Name | Privilege) by default, and with "Windows-style permissions" the Windows layout
/// ("Group or user names:" and "Permissions for %@" with Allow/Deny). The lock button (Finder
/// view) or [Edit…] (Windows view) makes the rows editable: [+] adds a user or group, [−]
/// removes an ACL principal, the gear menu offers Apply to Enclosed Items…, Make “%@” the Owner
/// and Revert Changes. Edits are written on Apply/OK as one ``PermissionsJob``; items the user
/// does not own go through the administrator path (D-55).
final class SecurityTab: NSObject, PropertiesTabContent, NSTableViewDataSource, NSTableViewDelegate {
    let tabID = PropertiesTabID.security
    var title: String { loc("properties.tab.security") }
    let contentView: NSView
    var preferredFirstResponder: NSView? { principalTable }
    let context: PropertiesContext
    var model: PropertiesModel { context.model }

    /// The state (nil until the ACL is loaded or when the item can't be read).
    private(set) var state: SecurityEditState?
    private(set) var accounts: PropertiesAccounts?
    /// The ACL entries with their origin (Advanced Security's "Inherited from").
    private(set) var aclInfos: [ACLEntryInfo] = []
    /// Whether the rows are editable (lock open / Edit…).
    private(set) var isEditing = false

    let objectNameValue = FormGridView.value(width: 360)
    let windowsStyleBox: NSButton
    let principalTable = NSTableView()
    let principalScroll = ListScrollView()
    let addButton: NSButton
    let removeButton: NSButton
    let actionsButton: NSPopUpButton
    let lockButton: NSButton
    let editButton: NSButton
    let advancedButton: NSButton
    let permissionsHeading = NSTextField(labelWithString: "")
    let permissionsGrid = NSGridView(numberOfColumns: 3, rows: 0)
    let unreadableNote = FormGridView.note(loc("properties.security.unreadable"), width: 360)
    let ownerNote = FormGridView.note("", width: 360)
    /// "Ignore ownership on this volume" of external HFS+ and APFS volumes (DEV-023, DEV-171).
    let ignoreOwnershipBox: NSButton
    private var permissionBoxes: [(WindowsPermission, allow: NSButton, deny: NSButton)] = []
    private var loadTask: Task<Void, Never>?
    /// The content; it tells the tab when the app text size changed its fonts, so the list and
    /// its columns widen before the window relayouts (A11Y-G083).
    private let stack: TextScaleObservingStackView
    /// Name | Privilege of the Finder view.
    private let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
    private let privilegeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("privilege"))
    /// The widths of the list and of its tool row (they grow with the app text size).
    private var listWidthConstraints: [NSLayoutConstraint] = []

    private var isWindowsStyle: Bool { windowsStyleBox.state == .on }

    init(context: PropertiesContext) {
        self.context = context
        windowsStyleBox = makeCheckbox(loc("properties.security.windowsStyle"), identifier: "properties.security.windowsStyle", target: nil, action: nil)
        addButton = makeButton("", identifier: "properties.security.add", target: nil, action: nil, help: loc("properties.security.addHelp"))
        removeButton = makeButton("", identifier: "properties.security.remove", target: nil, action: nil, help: loc("properties.security.removeHelp"))
        actionsButton = NSPopUpButton(frame: .zero, pullsDown: true)
        lockButton = makeButton("", identifier: "properties.security.lock", target: nil, action: nil)
        editButton = makeButton(loc("properties.security.edit"), identifier: "properties.security.edit", target: nil, action: nil)
        advancedButton = makeButton(loc("properties.security.advanced"), identifier: "properties.security.advanced", target: nil, action: nil)
        ignoreOwnershipBox = makeCheckbox(loc("properties.security.ignoreOwnership"), identifier: "properties.security.ignoreOwnership", target: nil,
                                          action: nil, help: loc("properties.security.ignoreOwnershipHelp"))
        stack = TextScaleObservingStackView()
        contentView = stack
        super.init()
        build()
        load()
    }

    isolated deinit {
        loadTask?.cancel()
    }

    // MARK: Building

    private func build() {
        let width = Self.listWidth
        let objectLabel = FormGridView.label(loc("properties.security.objectName"))
        objectNameValue.setAccessibilityTitleUIElement(objectLabel)
        objectNameValue.setAccessibleName(loc("properties.security.objectNameSpoken"))
        objectNameValue.setAccessibilityIdentifier("properties.security.objectName")
        let objectRow = FormGridView.row([objectLabel, objectNameValue], spacing: 6)
        windowsStyleBox.target = self
        windowsStyleBox.action = #selector(styleToggled(_:))
        let listLabel = NSTextField(labelWithString: loc("properties.security.groupOrUserNames"))
        nameColumn.title = loc("properties.security.column.name")
        nameColumn.width = 200
        privilegeColumn.title = loc("properties.security.column.privilege")
        privilegeColumn.width = Self.privilegeColumnWidth
        principalTable.addTableColumn(nameColumn)
        principalTable.addTableColumn(privilegeColumn)
        principalTable.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        principalTable.rowHeight = 22
        principalTable.usesAlternatingRowBackgroundColors = true
        principalTable.allowsEmptySelection = false
        principalTable.setAccessibleName(loc("properties.security.groupOrUserNamesSpoken"))
        principalTable.setAccessibilityIdentifier("properties.security.principals")
        principalTable.dataSource = self
        principalTable.delegate = self
        principalScroll.documentView = principalTable
        principalScroll.hasVerticalScroller = true
        principalScroll.borderType = .bezelBorder
        principalScroll.translatesAutoresizingMaskIntoConstraints = false
        listWidthConstraints.append(principalScroll.widthAnchor.constraint(equalToConstant: width))
        principalScroll.heightAnchor.constraint(equalToConstant: 130).isActive = true
        addButton.image = SymbolCatalog.image("plus", accessibilityDescription: loc("properties.security.addHelp"))
        addButton.bezelStyle = .smallSquare
        addButton.setAccessibleName(loc("properties.security.addHelp"))
        removeButton.image = SymbolCatalog.image("minus", accessibilityDescription: loc("properties.security.removeHelp"))
        removeButton.bezelStyle = .smallSquare
        removeButton.setAccessibleName(loc("properties.security.removeHelp"))
        actionsButton.bezelStyle = .smallSquare
        actionsButton.setAccessibleName(loc("properties.security.actions"))
        actionsButton.setAccessibilityIdentifier("properties.security.actions")
        lockButton.bezelStyle = .smallSquare
        // Named from the start: the rows load asynchronously, the lock is there before them
        // (A11Y-G060).
        updateLockButton()
        for control in [addButton, removeButton, actionsButton, lockButton] as [NSControl] { sizeToHitTarget(control) }
        for (button, action) in [(addButton, #selector(addPressed(_:))), (removeButton, #selector(removePressed(_:))),
                                 (lockButton, #selector(lockPressed(_:))), (editButton, #selector(lockPressed(_:))),
                                 (advancedButton, #selector(advancedPressed(_:)))] {
            button.target = self
            button.action = action
        }
        buildActionsMenu()
        let tools = FormGridView.row([addButton, removeButton, actionsButton, NSView(), lockButton], spacing: 4)
        tools.alignment = .centerY
        tools.translatesAutoresizingMaskIntoConstraints = false
        listWidthConstraints.append(tools.widthAnchor.constraint(equalToConstant: width))
        NSLayoutConstraint.activate(listWidthConstraints)
        permissionsHeading.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        permissionsHeading.setAccessibilityIdentifier("properties.security.permissionsFor")
        permissionsGrid.rowSpacing = 4
        permissionsGrid.columnSpacing = 24
        permissionsGrid.addRow(with: [NSGridCell.emptyContentView, FormGridView.label(loc("properties.security.allow")),
                                      FormGridView.label(loc("properties.security.deny"))])
        let windowsButtons = FormGridView.row([editButton, advancedButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        ignoreOwnershipBox.target = self
        ignoreOwnershipBox.action = #selector(ignoreOwnershipToggled(_:))
        for view in [objectRow, windowsStyleBox, unreadableNote, listLabel, principalScroll, tools, permissionsHeading, permissionsGrid, windowsButtons, ownerNote,
                     ignoreOwnershipBox] as [NSView] {
            stack.addArrangedSubview(view)
        }
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: windowsStyleBox)
        stack.setCustomSpacing(DialogMetrics.groupSpacing, after: tools)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.onTextScaleChange = { [weak self] _ in self?.fitColumns() }
        principalScroll.onScrollerStyleChange = { [weak self] in
            self?.fitColumns()
            self?.context.contentSizeDidChange()
        }
        fitColumns()
    }

    /// The lock's image, name and tooltip: "Click the lock to make changes" while locked,
    /// "Click the lock to prevent further changes" while editing.
    private func updateLockButton() {
        let name = isEditing ? loc("properties.security.lockSpoken") : loc("properties.security.unlockSpoken")
        lockButton.image = SymbolCatalog.image(isEditing ? "lock.open" : "lock", accessibilityDescription: name)
        lockButton.imagePosition = .imageOnly
        lockButton.setAccessibleName(name)
        lockButton.toolTip = name
    }

    private func buildActionsMenu() {
        let menu = NSMenu()
        let title = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        title.image = SymbolCatalog.image("ellipsis.circle", accessibilityDescription: loc("properties.security.actions"))
        menu.addItem(title)
        if model.entry?.isFolderLike == true {
            let apply = NSMenuItem(title: PermissionsJob.applyToEnclosedItemsTitle, action: #selector(applyToEnclosedItems(_:)), keyEquivalent: "")
            apply.target = self
            menu.addItem(apply)
        }
        let owner = NSMenuItem(title: loc("properties.security.makeOwnerGeneric"), action: #selector(makeOwner(_:)), keyEquivalent: "")
        owner.target = self
        owner.identifier = NSUserInterfaceItemIdentifier("makeOwner")
        menu.addItem(owner)
        let revert = NSMenuItem(title: loc("properties.security.revert"), action: #selector(revertChanges(_:)), keyEquivalent: "")
        revert.target = self
        menu.addItem(revert)
        actionsButton.menu = menu
    }

    // MARK: Loading

    private func load() {
        loadTask?.cancel()
        guard let entry = model.entry ?? model.entries.first, let attributes = entry.attributes else {
            state = nil
            refresh()
            return
        }
        let dataSource = context.dataSource
        let url = entry.url
        loadTask = Task { [weak self] in
            let entries = await dataSource.accessControlEntries(of: url)
            let accounts = await dataSource.accounts()
            guard !Task.isCancelled, let self else { return }
            var names: [PermissionPrincipal: String] = [:]
            for account in accounts.users + accounts.groups { names[account.principal] = account.name }
            for acl in attributes.accessControlEntries {
                switch acl.principal {
                case .user(let id, let name): names[PermissionPrincipal(kind: .user, id: id)] = name
                case .group(let id, let name): names[PermissionPrincipal(kind: .group, id: id)] = name
                case .unknown: break
                }
            }
            self.accounts = accounts
            self.aclInfos = entries
            self.state = SecurityEditState(isDirectory: attributes.isDirectory, mode: attributes.mode, ownerName: attributes.ownerName,
                                           groupName: attributes.groupName, entries: entries.map(\.entry), principalNames: names)
            self.refresh()
            self.context.contentDidLoad()
        }
    }

    /// The load in flight (tests await it).
    var pendingLoad: Task<Void, Never>? { loadTask }

    // MARK: Updating

    func modelDidChange(_ change: PropertiesModel.Change) {
        switch change {
        case .entries, .identity:
            if model.changes.permissions.isEmpty { load() }
        case .applying:
            refresh()
        case .changes, .sizes:
            break
        }
    }

    func commitEditing() {}

    private var isReloading = false

    private func refresh() {
        isReloading = true
        principalTable.reloadData()
        if principalTable.selectedRow < 0, !rows.isEmpty {
            principalTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        isReloading = false
        refreshControls()
    }

    /// Updates everything but the rows (selection changes).
    private func refreshControls() {
        objectNameValue.stringValue = model.entry?.url.path(percentEncoded: false) ?? model.summary.commonFolder ?? ""
        let readable = state != nil
        unreadableNote.isHidden = readable
        principalScroll.isHidden = !readable
        let windows = isWindowsStyle
        principalTable.tableColumns.last?.isHidden = windows
        permissionsHeading.isHidden = !windows || !readable
        permissionsGrid.isHidden = !windows || !readable
        editButton.isHidden = !windows
        advancedButton.isHidden = false
        lockButton.isHidden = windows
        let canEdit = model.canApply && readable
        updateLockButton()
        lockButton.isEnabled = canEdit
        editButton.isEnabled = canEdit && !isEditing
        addButton.isEnabled = canEdit && isEditing
        removeButton.isEnabled = canEdit && isEditing && (selectedRow?.isRemovable ?? false)
        actionsButton.isEnabled = canEdit && isEditing
        if let item = actionsButton.menu?.items.first(where: { $0.identifier?.rawValue == "makeOwner" }) {
            if let row = selectedRow, row.principal?.kind == .user {
                item.title = loc("properties.security.makeOwner \(row.name)")
                item.isEnabled = true
            } else {
                item.title = loc("properties.security.makeOwnerGeneric")
                item.isEnabled = false
            }
        }
        actionsButton.menu?.autoenablesItems = false
        refreshPermissionsGrid()
        let owner = state?.ownerName ?? model.entry?.attributes?.ownerName ?? ""
        ownerNote.stringValue = owner.isEmpty ? "" : loc("properties.security.owner \(owner)")
        ownerNote.isHidden = owner.isEmpty
        let volume = model.entry?.volume
        ignoreOwnershipBox.isHidden = !(volume?.capabilities.canIgnoreOwnership ?? false)
        ignoreOwnershipBox.state = (model.changes.ignoresOwnership ?? volume?.ignoresOwnership ?? false) ? .on : .off
        ignoreOwnershipBox.isEnabled = model.canApply
    }

    /// Records "Ignore ownership on this volume"; it is written on Apply/OK through the
    /// administrator (`diskutil disableOwnership|enableOwnership`).
    @objc private func ignoreOwnershipToggled(_ sender: NSButton) {
        let current = model.entry?.volume?.ignoresOwnership ?? false
        let value = sender.state == .on
        model.changes.ignoresOwnership = value == current ? nil : value
    }

    private var rows: [SecurityRow] { state?.rows ?? [] }

    private var selectedRow: SecurityRow? {
        rows.indices.contains(principalTable.selectedRow) ? rows[principalTable.selectedRow] : nil
    }

    private func refreshPermissionsGrid() {
        while permissionsGrid.numberOfRows > 1 { permissionsGrid.removeRow(at: 1) }
        permissionBoxes.removeAll()
        guard let row = selectedRow, let state else { return }
        permissionsHeading.stringValue = loc("properties.security.permissionsFor \(row.name)")
        for permission in WindowsPermission.rows(isDirectory: state.isDirectory) {
            let allow = NSButton(checkboxWithTitle: "", target: self, action: #selector(permissionToggled(_:)))
            let deny = NSButton(checkboxWithTitle: "", target: self, action: #selector(permissionToggled(_:)))
            allow.state = row.allowed.contains(permission) ? .on : .off
            deny.state = row.denied.contains(permission) ? .on : .off
            let editable = isEditing && permission != .specialPermissions && model.canApply
            allow.isEnabled = editable
            deny.isEnabled = editable && row.principal != nil
            allow.setAccessibleName(loc("properties.security.allowSpoken \(permission.localizedName)"))
            deny.setAccessibleName(loc("properties.security.denySpoken \(permission.localizedName)"))
            allow.setAccessibilityIdentifier("properties.security.allow.\(permission.rawValue)")
            deny.setAccessibilityIdentifier("properties.security.deny.\(permission.rawValue)")
            permissionsGrid.addRow(with: [NSTextField(labelWithString: permission.localizedName), allow, deny])
            permissionBoxes.append((permission, allow, deny))
        }
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isReloading else { return }
        refreshControls()
    }

    /// The privilege column is as wide as its longest choice at the app text size, so "Read &
    /// Write" / „Lesen & Schreiben“ is never cut off when the text grows (A11Y-G083); the list
    /// widens so the name column keeps at least its scaled minimum, and the names take the rest
    /// and truncate with their full text as tooltip.
    func fitColumns() {
        let factor = context.environment.textScaling.factor
        let labelFont = NSFont.systemFont(ofSize: DialogTextScaling.scaledSize(NSFont.systemFontSize, factor: factor))
        let popUpFont = NSFont.systemFont(ofSize: DialogTextScaling.scaledSize(NSFont.smallSystemFontSize, factor: factor))
        let titles = FinderPrivilege.allCases.map(\.localizedTitle)
        func widest(_ font: NSFont) -> CGFloat {
            titles.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        }
        // A label cell needs its text plus the cell padding; a pop-up its text plus the arrows.
        let needed = ceil(max(widest(labelFont) + 8, widest(popUpFont) + 34))
        privilegeColumn.width = max(Self.privilegeColumnWidth, needed)
        let spacing = 2 * principalTable.intercellSpacing.width
        // The border and, with "Show scroll bars: Always", the legacy scroller's width.
        let chrome = max(Self.listWidth - Self.designContentWidth, principalScroll.contentChrome)
        let minimumName = ceil(Self.minimumNameWidth * CGFloat(factor))
        let listWidth = max(Self.listWidth, privilegeColumn.width + minimumName + spacing + chrome)
        for constraint in listWidthConstraints { constraint.constant = listWidth }
        nameColumn.width = max(minimumName, listWidth - chrome - spacing - privilegeColumn.width)
    }

    /// The width of the list's rows at the design width.
    private static let designContentWidth: CGFloat = listWidth - 2

    /// The design width of the privilege column.
    static let privilegeColumnWidth: CGFloat = 160
    /// The narrowest name column (names truncate with a tooltip).
    static let minimumNameWidth: CGFloat = 80
    /// The width of the list and its tool row.
    static let listWidth: CGFloat = 380

    /// New rows take the app text size (A11Y-G081).
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        context.environment.textScaling.prepare(rowView)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
        let row = rows[index]
        if tableColumn?.identifier.rawValue == "privilege" {
            guard isEditing, model.canApply else {
                let text = NSTextField(labelWithString: row.privilege.localizedTitle)
                text.lineBreakMode = .byTruncatingTail
                text.toolTip = row.privilege.localizedTitle
                text.setAccessibleName(loc("properties.security.privilegeSpoken \(row.name)"))
                return text
            }
            let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
            popUp.controlSize = .small
            popUp.addItems(withTitles: FinderPrivilege.allCases.map(\.localizedTitle))
            popUp.selectItem(at: FinderPrivilege.allCases.firstIndex(of: row.privilege) ?? 0)
            popUp.tag = index
            popUp.target = self
            popUp.action = #selector(privilegeChosen(_:))
            popUp.setAccessibleName(loc("properties.security.privilegeSpoken \(row.name)"))
            popUp.setAccessibilityIdentifier("properties.security.privilege.\(row.id)")
            return popUp
        }
        let suffix: String = switch row.role {
        case .owner: loc("properties.security.meSuffix")
        case .group, .everyone, .accessControlEntry: ""
        }
        let text = NSTextField(labelWithString: row.name + (row.role == .owner && accounts?.users.first(where: { $0.principal.id == accounts?.currentUserID })?.name == row.name ? suffix : ""))
        if row.isInherited { text.textColor = .secondaryLabelColor }
        text.lineBreakMode = .byTruncatingTail
        text.toolTip = text.stringValue
        return text
    }

    // MARK: Actions

    @objc private func styleToggled(_ sender: NSButton) {
        refreshControls()
    }

    @objc private func lockPressed(_ sender: Any?) {
        isEditing.toggle()
        if !isEditing { commitState() }
        principalTable.reloadData()
        refresh()
    }

    @objc private func privilegeChosen(_ sender: NSPopUpButton) {
        guard rows.indices.contains(sender.tag), var state else { return }
        state.setPrivilege(FinderPrivilege.allCases[max(0, sender.indexOfSelectedItem)], for: rows[sender.tag])
        self.state = state
        commitState()
        refresh()
    }

    @objc private func permissionToggled(_ sender: NSButton) {
        guard let row = selectedRow, var state, let entry = permissionBoxes.first(where: { $0.allow === sender || $0.deny === sender }) else { return }
        if sender === entry.allow {
            state.setPermission(entry.0, allowed: sender.state == .on, denied: nil, for: row)
        } else {
            state.setPermission(entry.0, allowed: nil, denied: sender.state == .on, for: row)
        }
        self.state = state
        commitState()
        refresh()
    }

    /// Adds a user or group through the account picker.
    func addPrincipal(_ account: PropertiesAccount) {
        guard var state else { return }
        state.add(account.principal, name: account.name)
        self.state = state
        commitState()
        principalTable.reloadData()
        if let index = rows.firstIndex(where: { $0.principal == account.principal }) {
            principalTable.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
        refresh()
    }

    @objc private func addPressed(_ sender: Any?) {
        guard let accounts else { return }
        Task {
            let picker = PrincipalPickerSheet(accounts: accounts)
            guard let account = await picker.run(host: context.host, placement: context.sheetPlacement) else { return }
            addPrincipal(account)
        }
    }

    @objc private func removePressed(_ sender: Any?) {
        guard let row = selectedRow, row.isRemovable, var state else { return }
        state.remove(row)
        self.state = state
        commitState()
        principalTable.reloadData()
        refresh()
    }

    @objc private func applyToEnclosedItems(_ sender: Any?) {
        guard let url = model.entry?.url else { return }
        Task {
            let content = AlertContent(message: PermissionsJob.applyToEnclosedItemsConfirmation(for: url), style: .warning, buttons: [
                DialogButtonSpec(id: "apply", title: loc("properties.security.applyToEnclosed"), role: .default),
                DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel),
            ])
            guard await model.runAlert(content).buttonID == "apply" else { return }
            await model.app.operations.submit(.setPermissions(targets: [url], operation: .applyToEnclosedItems),
                                              origin: OperationOrigin(selectsResults: false), checksDestination: false)
        }
    }

    @objc private func makeOwner(_ sender: Any?) {
        guard let row = selectedRow, let principal = row.principal, principal.kind == .user, let url = model.entry?.url else { return }
        Task {
            await model.app.operations.submit(.setPermissions(targets: [url], operation: .takeOwnership(uid: principal.id, recursive: false)),
                                              origin: OperationOrigin(selectsResults: false), checksDestination: false)
        }
    }

    @objc private func revertChanges(_ sender: Any?) {
        guard var state else { return }
        state.revert()
        self.state = state
        commitState()
        principalTable.reloadData()
        refresh()
    }

    @objc private func advancedPressed(_ sender: Any?) {
        guard let url = model.entry?.url, let state else { return }
        Task { await AdvancedSecuritySheet(context: context, url: url, state: state, infos: aclInfos, accounts: accounts).run() }
    }

    /// Writes the edits into the pending changes.
    private func commitState() {
        model.changes.permissions = state?.changes ?? []
    }
}

/// "Add User or Group": the local users and groups with a search field (PANE-121). MacExplorer
/// lists the accounts itself (`getpwent`/`getgrent`) instead of linking the Collaboration
/// framework's identity picker.
final class PrincipalPickerSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    let window: DialogWindow
    let searchField = NSSearchField()
    let tableView = NSTableView()
    let chooseButton: DialogButton
    let cancelButton: DialogButton
    private let accounts: [PropertiesAccount]
    private(set) var visible: [PropertiesAccount] = []
    private var session: DialogSession<PropertiesAccount?>?

    init(accounts: PropertiesAccounts) {
        self.accounts = accounts.users + accounts.groups
        chooseButton = DialogButton(spec: DialogButtonSpec(id: "select", title: loc("properties.security.picker.select"), role: .default), target: nil, action: nil)
        cancelButton = DialogButton(spec: DialogButtonSpec(id: "cancel", title: loc("dialog.cancel"), role: .cancel), target: nil, action: nil)
        let heading = FormGridView.heading(loc("properties.security.picker.title"))
        searchField.placeholderString = loc("properties.security.picker.search")
        searchField.setAccessibilityIdentifier("properties.security.picker.search")
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("account"))
        column.width = 320
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.rowHeight = 22
        tableView.setAccessibleName(loc("properties.security.picker.title"))
        tableView.setAccessibilityIdentifier("properties.security.picker.list")
        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 340).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 220).isActive = true
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.widthAnchor.constraint(equalToConstant: 340).isActive = true
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = DialogMetrics.buttonSpacing
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.widthAnchor.constraint(equalToConstant: 340).isActive = true
        buttons.addView(cancelButton, in: .trailing)
        buttons.addView(chooseButton, in: .trailing)
        let stack = NSStackView(views: [heading, searchField, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DialogMetrics.spacing
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        window = DialogWindow(contentView: stack, title: loc("properties.security.picker.title"))
        window.cancelButton = cancelButton
        super.init()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(choosePressed(_:))
        searchField.delegate = self
        chooseButton.target = self
        chooseButton.action = #selector(choosePressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        filter("")
        window.setContentSize(stack.fittingSize)
        window.initialFirstResponder = searchField
    }

    func run(host: any DialogPresentationHost, placement: DialogPlacement) async -> PropertiesAccount? {
        let session = DialogSession<PropertiesAccount?>(window: window, host: host, placement: placement)
        self.session = session
        return await session.run(cancelResult: nil)
    }

    func filter(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        visible = trimmed.isEmpty ? accounts : accounts.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed) || ($0.fullName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
        tableView.reloadData()
        if !visible.isEmpty { tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false) }
        chooseButton.isEnabled = !visible.isEmpty
    }

    func controlTextDidChange(_ obj: Notification) { filter(searchField.stringValue) }

    func numberOfRows(in tableView: NSTableView) -> Int { visible.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let account = visible[row]
        let image = NSImageView(image: SymbolCatalog.image(account.isGroup ? "person.2" : "person", accessibilityDescription: nil))
        image.hideFromAccessibility()
        let title = account.fullName.map { "\($0) (\(account.name))" } ?? account.name
        let text = NSTextField(labelWithString: title)
        let row = FormGridView.row([image, text], spacing: 6)
        row.alignment = .centerY
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.staticText)
        row.setAccessibleName(account.isGroup ? loc("properties.security.picker.group \(title)") : title)
        return row
    }

    @objc private func choosePressed(_ sender: Any?) {
        guard visible.indices.contains(tableView.selectedRow) else { return }
        session?.finish(visible[tableView.selectedRow])
    }

    @objc private func cancelPressed(_ sender: Any?) {
        session?.finish(nil)
    }

    /// Chooses an account (tests).
    func choose(_ account: PropertiesAccount) {
        session?.finish(account)
    }
}
